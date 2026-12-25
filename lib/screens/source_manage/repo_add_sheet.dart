import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../components/common/input.dart';
import '../../../../../../components/common/popup.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../core/source_repo.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/frame.dart';
import '../../../../../../utils/log.dart' as logger;
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import '../../../../../../components/ios/ios_prominent_button.dart';

/// 「添加源仓库」弹层：输入 Git 仓库地址，下载并导入其中全部 latest.js（平台源、音乐源、音频源、主题、均衡器），
/// 添加过程中在按钮上显示分阶段进度。通过 [SourceRepoAddSheetState.show] 打开。
class SourceRepoAddSheet extends StatefulWidget {
  /// 添加成功后的回调（例如均衡器需要重新套用）。
  final Future<void> Function()? onAdded;
  const SourceRepoAddSheet({super.key, this.onAdded});
  @override
  State<SourceRepoAddSheet> createState() => SourceRepoAddSheetState();
}

class SourceRepoAddSheetState extends State<SourceRepoAddSheet> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  final _inputKey = GlobalKey<MuseloInputState>();
  final _controller = TextEditingController();
  bool _mounted = false;
  SourceRepoProgress? _progress;

  bool get _busy => _progress != null;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  /// 打开弹层。传入 [url] 时填入并立即开始添加（用于导入链接或剪贴板内容是仓库地址、一键订阅官方仓库）；
  /// 否则在弹出动画后聚焦输入框。正在添加时只重新显示弹层，不打断进度。
  void show({String? url}) {
    if (!_busy) _controller.text = url ?? '';
    void open() {
      _popupKey.currentState?.setVisible(true);
      if (_busy) return;
      if (url != null) {
        _add();
      } else {
        Future.delayed(const Duration(milliseconds: 350), () => _inputKey.currentState?.focus());
      }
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
      // 剪贴板为空时用警告框说明，因为 iOS 上没有 toast。
      await showFailureAlert(context.t('user_api_import_paste_empty'), context: context);
      return;
    }
    _controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  void _fillOfficial() {
    _controller.value = TextEditingValue(text: officialSourceRepoUrl, selection: TextSelection.collapsed(offset: officialSourceRepoUrl.length));
  }

  Future<void> _add() async {
    if (_busy) return;
    final url = _controller.text.trim();
    // 地址不合法时输入框下已有提示且「添加」不可点，这里只拦截回车提交。
    if (parseRepoUrl(url) == null) return;
    _inputKey.currentState?.blur();
    setState(() => _progress = const SourceRepoProgress(SourceRepoStage.connect));
    try {
      final result = await addSourceRepo(url, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      final lines = [i18n.t('source_repo_add_success', {'summary': repoKindSummary(result.repoId)})];
      final hasMusic = (repoKindCounts(result.repoId)['music'] ?? 0) > 0;
      if (result.activeName != null) {
        lines.add(i18n.t('source_repo_add_music_active', {'name': result.activeName!}));
      } else if (hasMusic && !result.hadWorkingSource) {
        lines.add(i18n.t('source_repo_add_music_none'));
      }
      var message = lines.join('\n');
      if (result.audioActiveName != null) {
        message = '$message\n${i18n.t('source_repo_add_audio_active', {'name': result.audioActiveName!})}';
      }
      if (result.platformActiveName != null) {
        message = '$message\n${i18n.t('source_repo_add_platform_active', {'name': result.platformActiveName!})}';
      }
      toast(message, 'long');
      _controller.text = '';
      _popupKey.currentState?.setVisible(false);
      await widget.onAdded?.call();
    } catch (e, stack) {
      logger.log.error('add source repo failed: $e\n$stack');
      // 弹层保持打开、地址保留；先清除进度再弹窗，否则「重试」会被 _busy 挡住。
      if (mounted) setState(() => _progress = null);
      await showFailureAlert(i18n.t('source_repo_add_failed'), message: sourceRepoErrorText(e), onRetry: mounted ? _add : null);
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  String _progressText(SourceRepoProgress p) => switch (p.stage) {
        SourceRepoStage.connect => i18n.t('source_repo_stage_connect'),
        SourceRepoStage.download => i18n.t('source_repo_stage_download'),
        SourceRepoStage.import => i18n.t('source_repo_stage_import', {'done': '${p.done}', 'total': '${p.total}'}),
        SourceRepoStage.init => i18n.t('source_repo_stage_init', {'name': p.name}),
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
      title: context.t('source_repo_add_title'),
      maxWidth: scaleSizeW(560),
      tintAmount: 0.95,
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = context.theme;
    final text = _controller.text.trim();
    final valid = parseRepoUrl(text) != null;
    // 有输入但不是合法的仓库地址时，在输入框下方用红色脚注说明，并禁用「添加」。
    final invalid = text.isNotEmpty && !valid;
    return SingleChildScrollView(
      padding: EdgeInsets.only(top: MuseloSpace.xs, bottom: MuseloSpace.md),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        IosSection(
          footer: context.t('source_repo_add_footer'),
          children: [
            IosRowShell(
              child: Row(children: [
                Icon(CupertinoIcons.link, size: scaleSizeW(18), color: IosColors.secondaryLabel(theme)),
                SizedBox(width: MuseloSpace.sm),
                Expanded(
                  child: MuseloInput(
                    key: _inputKey,
                    controller: _controller,
                    placeholder: context.t('source_repo_url_placeholder'),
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
            // 一键填入官方源仓库地址（仍需点「添加」确认），已订阅时不显示。
            if (!officialSourceRepoSubscribed)
              IosRow(
                title: context.t('source_repo_add_official'),
                tinted: !_busy,
                leading: Icon(CupertinoIcons.checkmark_seal, size: scaleSizeW(20), color: IosColors.tint(theme)),
                onTap: _busy ? null : _fillOfficial,
              ),
          ],
        ),
        if (invalid && !_busy)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + IosMetrics.rowInset, 0, IosMetrics.groupInset + IosMetrics.rowInset, MuseloSpace.md),
            child: MuseloText(context.t('source_repo_err_url'), size: IosType.ptFootnote, color: IosColors.destructiveText(theme)),
          ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: IosMetrics.groupInset),
          child: IosProminentButton(
            _progress == null ? context.t('source_repo_add_btn') : _progressText(_progress!),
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
