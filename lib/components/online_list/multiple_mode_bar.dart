import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../utils/bar_animation.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/text.dart';
import '../glass/glass.dart';
import '../ios/ios_theme.dart';
import '../../theme/tokens/tokens.dart';

/// 多选方式：'single'（逐首切换）| 'range'（区间选择）。
typedef SelectMode = String;

/// 多选顶栏高度；列表进入多选时在顶部预留同样高度的空白。
double get multiSelectBarHeight => scaleSizeH(MuseloSize.ptTouchTarget);

/// 在线列表的多选顶栏，布局与收藏页一致：〔全选 / 取消全选〕〔已选择 N 首〕〔完成〕。
///
/// 批量操作位于底部工具栏（取代标签栏，见 OnlineList），「区间选择」放在工具栏的「⋯」中。
/// 由父组件通过 [MultipleModeBarState.show] / [MultipleModeBarState.exitSelectMode] 控制显隐。
class MultipleModeBar extends StatefulWidget {
  final void Function(bool isAll) onSelectAll;
  final VoidCallback onExitSelectMode;
  final ValueListenable<int> selectedCount;

  /// 列表铺到状态栏下方时（歌单详情）顶栏需让出的状态栏高度；首页中列表位于页眉下方，为 0。
  final double topInset;
  const MultipleModeBar({
    super.key,
    required this.onSelectAll,
    required this.onExitSelectMode,
    required this.selectedCount,
    this.topInset = 0,
  });
  @override
  State<MultipleModeBar> createState() => MultipleModeBarState();
}

class MultipleModeBarState extends State<MultipleModeBar> with SingleTickerProviderStateMixin {
  late final LegacyBarAnimation _anim;
  bool _isSelectAll = false;

  void show() => _anim.show();

  /// 同步全选状态（列表侧全选 / 取消全选后回调）。
  void setIsSelectAll(bool isAll) {
    if (mounted && isAll != _isSelectAll) setState(() => _isSelectAll = isAll);
  }

  void exitSelectMode() {
    _anim.hide();
    setIsSelectAll(false);
  }

  @override
  void initState() {
    super.initState();
    _anim = LegacyBarAnimation(vsync: this, hiddenY: -20);
    _anim.addListener(_onAnimationChanged);
  }

  void _onAnimationChanged() {
    setState(() {});
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _anim.commitView();
    if (!_anim.rendered) return const SizedBox.shrink();
    final theme = context.theme;
    Widget textBtn(String text, VoidCallback onPress, {bool bold = false}) => MuseloTouchableOpacity(
          activeOpacity: 0.5,
          onPress: onPress,
          child: SizedBox(
            height: double.infinity,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: IosMetrics.groupInset),
              child: Center(
                child: MuseloText(text, color: IosColors.tint(theme), size: IosType.ptBody, fontWeight: bold ? MuseloType.semibold : MuseloType.regular),
              ),
            ),
          ),
        );
    final topInset = widget.topInset;
    // 玻璃不能套 Opacity（背景模糊会采样到错误的背景），所以出现 / 消失只做从顶部滑入滑出。
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: multiSelectBarHeight + topInset,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _anim,
          builder: (context, child) => FractionalTranslation(translation: Offset(0, _anim.opacity - 1), child: child),
          child: GlassBar(
            child: Padding(
              padding: EdgeInsets.only(top: topInset),
              child: Row(children: [
                textBtn(
                  context.t(_isSelectAll ? 'list_select_unall' : 'list_select_all'),
                  () {
                    final v = !_isSelectAll;
                    setState(() => _isSelectAll = v);
                    widget.onSelectAll(v);
                  },
                ),
                Expanded(
                  child: Center(
                    child: ValueListenableBuilder<int>(
                      valueListenable: widget.selectedCount,
                      builder: (context, n, _) => Semantics(
                        header: true,
                        liveRegion: true,
                        child: MuseloText(
                          n == 0 ? context.t('list_select_title') : context.t('list_selected_count', {'num': n}),
                          size: IosType.ptBody,
                          fontWeight: MuseloType.semibold,
                          color: theme.tokens.label,
                          numberOfLines: 1,
                        ),
                      ),
                    ),
                  ),
                ),
                textBtn(context.t('list_select_done'), widget.onExitSelectMode, bold: true),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
