import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../components/common/input.dart';
import '../../../../../../components/common/popup.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../components/source_selector.dart' show SourceNameTypeBuilder;
import '../../../../../../config/legacy_values.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/songlist/state.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/frame.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import '../../../../../../components/ios/ios_chip.dart';
import '../../../../../../components/ios/ios_prominent_button.dart';

/// 链接域名 → 平台。只用于自动切换平台，认不出时保持用户的选择。
const _hostSources = <(String, String)>[
  ('kuwo.cn', 'kw'),
  ('kugou.com', 'kg'),
  ('qq.com', 'tx'),
  ('163.com', 'wy'),
  ('163cn.tv', 'wy'),
  ('migu.cn', 'mg'),
  ('bilibili.com', 'bi'),
  ('b23.tv', 'bi'),
  ('tingyouba.com', 'ty'),
  ('tingyoufm.com', 'ty'),
  ('tingyou.fm', 'ty'),
  ('yuetingba.cn', 'yt'),
  ('qtfm.cn', 'qt'),
];

String? _detectSource(String text) {
  final lower = text.toLowerCase();
  for (final (host, source) in _hostSources) {
    if (lower.contains(host)) return source;
  }
  return null;
}

/// 「打开歌单」面板：平台选择胶囊、链接输入（可粘贴）、打开按钮与说明。
class OpenListModal extends StatefulWidget {
  final void Function(String id, String source) onOpenId;
  const OpenListModal({super.key, required this.onOpenId});
  @override
  State<OpenListModal> createState() => OpenListModalState();
}

  // 输入变化时按链接域名自动切换平台。
class OpenListModalState extends State<OpenListModal> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  final _inputKey = GlobalKey<MuseloInputState>();
  final _controller = TextEditingController();
  bool _mounted = false;
  String _source = 'kw';

  /// 由链接自动识别出的平台（用于脚注提示）；识别出的平台没有平台源时为 null。
  String? _detected;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  void _onChanged() {
    final detected = _detectSource(_controller.text);
    final usable = detected != null && songlistState.sources.contains(detected) ? detected : null;
    setState(() {
      _detected = usable;
      if (usable != null) _source = usable;
    });
  }

  /// 打开面板：清空输入、预选平台 [source]，弹出动画后（约 350ms）聚焦输入框。首次调用时才挂载。
  void show(String source) {
    _source = source;
    _controller.text = '';
    void open() {
      _popupKey.currentState?.setVisible(true);
      Future.delayed(const Duration(milliseconds: 350), () => _inputKey.currentState?.focus());
    }

    if (_mounted) {
      setState(() {});
      open();
    } else {
      setState(() => _mounted = true);
      requestAnimationFrameWhenMounted(_popupKey, open);
    }
  }

  Future<void> _paste() async {
    final text = legacyTrim((await Clipboard.getData('text/plain'))?.text ?? '');
    if (!mounted) return;
    if (text.isEmpty) {
      // 剪贴板为空：用警告框说明（iOS 没有 toast）
      await showFailureAlert(context.t('user_api_import_paste_empty'), context: context);
      return;
    }
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
  }

  // 打开歌单：输入超过 500 字符时截断，收起键盘与面板后回调。
  void _handleConfirm() {
    var id = legacyTrim(_controller.text);
    if (id.isEmpty) return;
    if (id.length > 500) id = id.substring(0, 500);
    _inputKey.currentState?.blur();
    _popupKey.currentState?.setVisible(false);
    widget.onOpenId(id, _source);
  }

  // 手动选平台后清掉「已自动识别」的提示。
  void _setSource(String source) {
    if (source == _source) return;
    IosHaptics.selection();
    setState(() {
      _source = source;
      _detected = null;
    });
  }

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
      title: context.t('songlist_open_title'),
      maxWidth: scaleSizeW(560),
      tintAmount: 0.95,
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = context.theme;
    final hasText = legacyTrim(_controller.text).isNotEmpty;
    return SourceNameTypeBuilder(
      builder: (context, nameType) {
        final sourceName = context.t('source_${nameType}_$_source');
        return SingleChildScrollView(
          padding: EdgeInsets.only(top: MuseloSpace.xs, bottom: MuseloSpace.md),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: scaleSizeH(32),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: IosMetrics.groupInset),
                children: [
                  for (final s in songlistState.sources)
                    Padding(
                      padding: EdgeInsetsDirectional.only(end: MuseloSpace.sm),
                      child: IosChip(label: context.t('source_${nameType}_$s'), active: s == _source, onPress: () => _setSource(s)),
                    ),
                ],
              ),
            ),
            SizedBox(height: MuseloSpace.md),
            IosSection(
              footer: _detected != null
                  ? context.t('songlist_open_detected', {'name': sourceName})
                  : context.t('songlist_open_source_hint', {'name': sourceName}),
              children: [
                IosRowShell(
                  child: Row(children: [
                    Icon(CupertinoIcons.link, size: scaleSizeW(18), color: IosColors.secondaryLabel(theme)),
                    SizedBox(width: MuseloSpace.sm),
                    Expanded(
                      child: MuseloInput(
                        key: _inputKey,
                        controller: _controller,
                        placeholder: context.t('songlist_open_input_placeholder'),
                        size: IosType.ptBody,
                        keyboardType: TextInputType.url,
                        clearBtn: true,
                        returnKeyType: TextInputAction.go,
                        padding: EdgeInsets.zero,
                        onSubmitEditing: (_) => _handleConfirm(),
                      ),
                    ),
                    if (_controller.text.isNotEmpty)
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
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(start: MuseloSpace.sm),
                            child: Icon(CupertinoIcons.xmark_circle_fill, size: scaleSizeW(18), color: IosColors.tertiaryLabel(theme)),
                          ),
                        ),
                      ),
                  ]),
                ),
                IosRow(
                  title: context.t('user_api_import_paste_clipboard'),
                  tinted: true,
                  leading: Icon(CupertinoIcons.doc_on_clipboard, size: scaleSizeW(20), color: IosColors.tint(theme)),
                  onTap: _paste,
                ),
              ],
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: IosMetrics.groupInset),
              child: IosProminentButton(context.t('songlist_open_btn'), onPress: hasText ? _handleConfirm : null),
            ),
            SizedBox(height: MuseloSpace.lg),
            IosSection(
              header: context.t('songlist_open_notes'),
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: MuseloSpace.lg, vertical: MuseloSpace.md),
                  child: MuseloText(
                    context.t('songlist_open_input_tip'),
                    size: IosType.ptFootnote,
                    color: IosColors.secondaryLabel(theme),
                  ),
                ),
              ],
            ),
          ]),
        );
      },
    );
  }
}
