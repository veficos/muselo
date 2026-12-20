import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../components/common/input.dart';
import '../../../../../../components/common/popup.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../core/music_repo.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/frame.dart';
import '../../../../../../utils/log.dart' as logger;
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import '../../../../../../components/ios/ios_prominent_button.dart';

/// 「添加音乐仓库」底部 sheet：输入 Git 仓库地址，下载并导入其中全部 latest.js 音乐源。
/// 音乐仓库操作失败时给用户看的原因：[MusicRepoException] 的本地化说明可以展示，
/// 但去掉末尾括号里的 HTTP 状态码等技术细节（原文已写入日志）；其他异常给出通用说明。
String musicRepoErrorText(Object e) {
  if (e is MusicRepoException) return e.message.replaceFirst(RegExp(r'\s*\([^()]*\)$'), '');
  return i18n.t('music_repo_err_generic');
}

class MusicRepoAddSheet extends StatefulWidget {
  const MusicRepoAddSheet({super.key});
  @override
  State<MusicRepoAddSheet> createState() => MusicRepoAddSheetState();
}

class MusicRepoAddSheetState extends State<MusicRepoAddSheet> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  final _inputKey = GlobalKey<MuseloInputState>();
  final _controller = TextEditingController();
  bool _mounted = false;
  MusicRepoProgress? _progress;

  bool get _busy => _progress != null;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  void show() {
    if (!_busy) _controller.text = '';
    void open() {
      _popupKey.currentState?.setVisible(true);
      if (!_busy) Future.delayed(const Duration(milliseconds: 350), () => _inputKey.currentState?.focus());
    }

    if (_mounted) {
      open();
    } else {
      setState(() => _mounted = true);
      requestAnimationFrameWhenMounted(_popupKey, open);
    }
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData('text/plain'))?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      // 粘贴没有结果：用警告框说明（iOS 没有 toast）
      await showFailureAlert(context.t('user_api_import_paste_empty'), context: context);
      return;
    }
    _controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  void _fillDefault() {
    _controller.value = TextEditingValue(text: defaultMusicRepoUrl, selection: TextSelection.collapsed(offset: defaultMusicRepoUrl.length));
  }

  Future<void> _add() async {
    if (_busy) return;
    final url = _controller.text.trim();
    // 地址不合法时输入框下方已有提示、「添加」不可点；这里只防回车提交
    if (parseRepoUrl(url) == null) return;
    _inputKey.currentState?.blur();
    setState(() => _progress = const MusicRepoProgress(MusicRepoStage.connect));
    try {
      final result = await addMusicRepo(url, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      final count = '${result.sync.added.length}';
      String message;
      if (result.activeName != null) {
        message = i18n.t('music_repo_add_success_active', {'count': count, 'name': result.activeName!});
      } else if (result.hadWorkingSource) {
        message = i18n.t('music_repo_add_success', {'count': count});
      } else {
        message = i18n.t('music_repo_add_success_none', {'count': count});
      }
      if (result.audioActiveName != null) {
        message = '$message\n${i18n.t('music_repo_add_audio_active', {'name': result.audioActiveName!})}';
      }
      if (result.platformActiveName != null) {
        message = '$message\n${i18n.t('music_repo_add_platform_active', {'name': result.platformActiveName!})}';
      }
      toast(message, 'long');
      _controller.text = '';
      _popupKey.currentState?.setVisible(false);
    } catch (e, stack) {
      logger.log.error('add music repo failed: $e\n$stack');
      // sheet 保持打开，地址还在：警告框说明原因，重试只需再点一次
      if (mounted) setState(() => _progress = null);
      await showFailureAlert(i18n.t('music_repo_add_failed'), message: musicRepoErrorText(e), onRetry: mounted ? _add : null);
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  String _progressText(MusicRepoProgress p) => switch (p.stage) {
        MusicRepoStage.connect => i18n.t('music_repo_stage_connect'),
        MusicRepoStage.download => i18n.t('music_repo_stage_download'),
        MusicRepoStage.import => i18n.t('music_repo_stage_import', {'done': '${p.done}', 'total': '${p.total}'}),
        MusicRepoStage.init => i18n.t('music_repo_stage_init', {'name': p.name}),
      };

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_mounted) return const SizedBox.shrink();
    return MuseloPopup(
      key: _popupKey,
      title: context.t('music_repo_add_title'),
      maxWidth: scaleSizeW(560),
      tintAmount: 0.95,
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = context.theme;
    final text = _controller.text.trim();
    final valid = parseRepoUrl(text) != null;
    // 有输入但不是合法的仓库地址：输入框下方用红色脚注说明，并禁用「添加」
    final invalid = text.isNotEmpty && !valid;
    return SingleChildScrollView(
      padding: EdgeInsets.only(top: MuseloSpace.xs, bottom: MuseloSpace.md),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        IosSection(
          footer: context.t('music_repo_add_footer'),
          children: [
            IosRowShell(
              child: Row(children: [
                Icon(CupertinoIcons.link, size: scaleSizeW(18), color: IosColors.secondaryLabel(theme)),
                SizedBox(width: MuseloSpace.sm),
                Expanded(
                  child: MuseloInput(
                    key: _inputKey,
                    controller: _controller,
                    placeholder: context.t('music_repo_url_placeholder'),
                    size: IosType.ptBody,
                    keyboardType: TextInputType.url,
                    returnKeyType: TextInputAction.go,
                    padding: EdgeInsets.zero,
                    editable: !_busy,
                    onSubmitEditing: (_) => _add(),
                  ),
                ),
                if (_controller.text.isNotEmpty && !_busy)
                  Semantics(
                    button: true,
                    label: context.t('search_history_clear'),
                    excludeSemantics: true,
                    child: MuseloTouchableOpacity(
                      activeOpacity: 0.5,
                      onPress: () {
                        _controller.clear();
                        _inputKey.currentState?.focus();
                      },
                      child: SizedBox.square(
                        dimension: IosMetrics.touchTarget,
                        child: Center(child: Icon(CupertinoIcons.xmark_circle_fill, size: scaleSizeW(18), color: IosColors.tertiaryLabel(theme))),
                      ),
                    ),
                  ),
              ]),
            ),
            IosRow(
              title: context.t('user_api_import_paste_clipboard'),
              tinted: !_busy,
              leading: Icon(CupertinoIcons.doc_on_clipboard, size: scaleSizeW(20), color: IosColors.tint(theme)),
              onTap: _busy ? null : _paste,
            ),
            // 一键填入默认音乐仓库地址，仍需点「添加」确认
            IosRow(
              title: context.t('music_repo_add_default'),
              tinted: !_busy,
              leading: Icon(CupertinoIcons.cube_box, size: scaleSizeW(20), color: IosColors.tint(theme)),
              onTap: _busy ? null : _fillDefault,
            ),
          ],
        ),
        if (invalid && !_busy)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + IosMetrics.rowInset, 0, IosMetrics.groupInset + IosMetrics.rowInset, MuseloSpace.md),
            child: MuseloText(context.t('music_repo_err_url'), size: IosType.ptFootnote, color: IosColors.destructiveText(theme)),
          ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: IosMetrics.groupInset),
          child: IosProminentButton(
            _progress == null ? context.t('music_repo_add_btn') : _progressText(_progress!),
            loading: _busy,
            onPress: valid && !_busy ? _add : null,
          ),
        ),
        SizedBox(height: MuseloSpace.lg),
        IosSection(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: MuseloSpace.lg, vertical: MuseloSpace.md),
              child: MuseloText(context.t('user_api_note'), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
            ),
          ],
        ),
      ]),
    );
  }
}
