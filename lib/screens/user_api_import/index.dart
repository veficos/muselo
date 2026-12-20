import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, TextInputAction;
import 'package:flutter/widgets.dart';

import '../../components/common/button.dart';
import '../../components/common/input.dart';
import '../../components/common/text.dart';
import '../../components/glass/glass_segmented.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../store/user_api/index.dart' as user_api;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/log.dart' as logger;
import '../../utils/pixel_ratio.dart';
import '../../utils/request.dart';
import '../../utils/tools.dart';
import '../home/views/setting/settings/basic/user_api_edit_modal/action.dart';
import '../home/views/setting/settings/basic/user_api_edit_modal/script_import_export.dart';

const _maxScriptLength = 9000000;

enum _Mode { link, file }


/// 从音频源、平台源页面打开时文案换成对应种类（`_audio` / `_platform` 后缀的键）。
String _kindKey(String key) => userApiImportKind == 'music' ? key : '${key}_$userApiImportKind';

class UserApiImport extends StatefulWidget {
  final String componentId;
  const UserApiImport({super.key, required this.componentId});

  @override
  State<UserApiImport> createState() => _UserApiImportState();
}

class _UserApiImportState extends State<UserApiImport> {
  final _urlController = TextEditingController();
  final _inputKey = GlobalKey<MuseloInputState>();
  final _localKey = GlobalKey<ScriptImportExportState>();
  _Mode _mode = _Mode.link;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _urlController.addListener(_onUrlChanged);
  }

  @override
  void dispose() {
    _urlController.removeListener(_onUrlChanged);
    _urlController.dispose();
    super.dispose();
  }

  bool _lastValid = false, _lastEmpty = true;
  void _onUrlChanged() {
    final valid = _validUrl, empty = _urlController.text.isEmpty;
    if (valid != _lastValid || empty != _lastEmpty) {
      _lastValid = valid;
      _lastEmpty = empty;
      setState(() {});
    }
  }

  void _pop() => navigations.pop(widget.componentId);

  bool get _validUrl => RegExp(r'^https?://\S+').hasMatch(_urlController.text.trim());

  void _setMode(_Mode mode) {
    if (_importing || mode == _mode) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _mode = mode);
  }

  /// 粘贴剪贴板里的文字（iOS 常见的「粘贴」快捷操作）。
  Future<void> _paste() async {
    final text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      // 粘贴没有结果：用警告框说明（iOS 没有 toast）
      await showFailureAlert(i18n.t('user_api_import_paste_empty'), context: context);
      return;
    }
    _urlController.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  /// 源数量上限：到了上限就别让用户白跑一趟。
  bool _checkRoom() {
    if (user_api.state.list.where((a) => a['repo'] == null).length <= 20) return true;
    tipDialog(message: i18n.t('user_api_max_tip'), btnText: i18n.t('ok'));
    return false;
  }

  Future<void> _importOnline() async {
    if (_importing) return;
    final url = _urlController.text.trim();
    // 链接不合法时「导入」按钮不可用、分组脚注已说明格式；这里只防键盘回车提交
    if (!_validUrl) return;
    if (!_checkRoom()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _importing = true);
    try {
      final resp = await httpFetch(url, RequestOptions(timeout: 60000)).promise;
      if (!resp.ok) throw 'HTTP ${resp.statusCode} ${resp.statusMessage}'.trim();
      final body = resp.body;
      if (body == null) throw 'Empty response';
      final script = body is String ? body : (resp.rawBody.isNotEmpty ? resp.rawBody : body.toString());
      if (script.length > _maxScriptLength) {
        await showFailureAlert(i18n.t('user_api_import_failed_tip'), message: i18n.t('user_api_import_err_too_large'));
        return;
      }
      if (await handleImportScript(script) && mounted) _pop();
    } catch (err) {
      // 下载失败：HTTP 状态等原始信息写日志；警告框说明原因，链接还在，重试只需再点一次
      logger.log.error('download user api ($url) failed: $err');
      if (mounted) setState(() => _importing = false);
      await showFailureAlert(i18n.t('user_api_import_failed_tip'), message: i18n.t('user_api_import_failed_download'), onRetry: mounted ? _importOnline : null);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _importLocal() {
    if (_importing || !_checkRoom()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _localKey.currentState?.import();
  }

  Widget? _navAction(BuildContext context) {
    if (_mode != _Mode.link) return null;
    return IosBarTextButton(context.t('user_api_btn_import'), primary: true, onPress: _validUrl ? _importOnline : null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IosNavBar(
            title: context.t(_kindKey('user_api_import_title')),
            onBack: _pop,
            busy: _importing && _mode == _Mode.link,
            trailing: _navAction(context),
          ),
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(top: scaleSizeH(4), bottom: scaleSizeH(32)),
              children: [
                const _Hero(),
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, 0, IosMetrics.groupInset, MuseloSpace.lg),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: scaleSizeW(360)),
                      child: GlassSegmented<_Mode>(
                        values: _Mode.values,
                        selected: _mode,
                        expand: true,
                        height: 32,
                        labelOf: (m) => context.t(m == _Mode.link ? 'user_api_import_mode_link' : 'user_api_import_mode_file'),
                        onChanged: _setMode,
                      ),
                    ),
                  ),
                ),
                if (_mode == _Mode.link) ...[
                  IosSection(
                    footer: _importing ? context.t('user_api_import_loading') : context.t('user_api_import_link_tip'),
                    children: [
                      IosRowShell(
                        child: Row(children: [
                          Icon(CupertinoIcons.link, size: scaleSizeW(18), color: IosColors.secondaryLabel(theme)),
                          SizedBox(width: MuseloSpace.sm),
                          Expanded(
                            child: MuseloInput(
                              key: _inputKey,
                              controller: _urlController,
                              placeholder: 'https://',
                              size: IosType.ptBody,
                              keyboardType: TextInputType.url,
                              clearBtn: true,
                              returnKeyType: TextInputAction.go,
                              editable: !_importing,
                              padding: EdgeInsets.zero,
                              onSubmitEditing: (_) => _importOnline(),
                            ),
                          ),
                          if (_urlController.text.isNotEmpty && !_importing)
                            Semantics(
                              button: true,
                              label: context.t('search_history_clear'),
                              excludeSemantics: true,
                              child: MuseloTouchableOpacity(
                                activeOpacity: 0.5,
                                onPress: () {
                                  _urlController.clear();
                                  _inputKey.currentState?.focus();
                                },
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(minWidth: IosMetrics.touchTarget, minHeight: IosMetrics.touchTarget),
                                  child: Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    widthFactor: 1,
                                    child: Icon(CupertinoIcons.xmark_circle_fill, size: scaleSizeW(18), color: IosColors.tertiaryLabel(theme)),
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      ),
                      IosRow(
                        title: context.t('user_api_import_paste_clipboard'),
                        tinted: true,
                        disabled: _importing,
                        leading: Icon(CupertinoIcons.doc_on_clipboard, size: scaleSizeW(20), color: IosColors.tint(theme)),
                        onTap: _paste,
                      ),
                    ],
                  ),
                ] else
                  IosSection(
                    footer: _importing ? context.t('user_api_import_loading') : context.t('user_api_import_file_tip'),
                    children: [
                      IosRow(
                        title: context.t('user_api_import_file_choose'),
                        tinted: true,
                        disabled: _importing,
                        leading: Icon(CupertinoIcons.doc_text_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
                        trailing: _importing ? CupertinoActivityIndicator(radius: scaleSizeW(8), color: IosColors.secondaryLabel(theme)) : null,
                        onTap: _importLocal,
                      ),
                    ],
                  ),
                IosSection(
                  footer: context.t('user_api_note'),
                  children: [
                    IosRow(
                      title: context.t('user_api_readme').trim().replaceAll(RegExp(r'[:：]$'), ''),
                      chevron: true,
                      onTap: () => navigations.pushUserApiDocScreen(widget.componentId),
                    ),
                  ],
                ),
                ScriptImportExport(
                  key: _localKey,
                  onImportStart: () {
                    if (mounted) setState(() => _importing = true);
                  },
                  onImportEnd: (ok) {
                    if (!mounted) return;
                    setState(() => _importing = false);
                    if (ok) _pop();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 页首：图标 + 大标题 + 一句话解释音乐源是什么。
class _Hero extends StatelessWidget {
  const _Hero();
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final icon = scaleSizeW(64);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + MuseloSpace.lg, MuseloSpace.sm, IosMetrics.groupInset + MuseloSpace.lg, MuseloSpace.xl),
      child: Column(children: [
        Container(
          width: icon,
          height: icon,
          decoration: ShapeDecoration(
            color: theme.tokens.accentSolid,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(icon * 0.24))),
          ),
          child: Icon(switch (userApiImportKind) { 'audio' => CupertinoIcons.headphones, 'platform' => CupertinoIcons.square_grid_2x2_fill, _ => CupertinoIcons.antenna_radiowaves_left_right }, size: icon * 0.52, color: theme.tokens.onAccent),
        ),
        SizedBox(height: MuseloSpace.md),
        MuseloText(
          context.t(_kindKey('user_api_import_hero_title')),
          size: IosType.ptTitle2,
          fontWeight: MuseloType.bold,
          color: IosColors.label(theme),
          textAlign: TextAlign.center,
        ),
        SizedBox(height: MuseloSpace.xs),
        MuseloText(
          context.t(_kindKey('user_api_import_intro')),
          size: IosType.ptFootnote,
          color: IosColors.secondaryLabel(theme),
          textAlign: TextAlign.center,
        ),
      ]),
    );
  }
}
