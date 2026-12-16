import 'package:flutter/widgets.dart';

import 'package:flutter/foundation.dart' show ValueListenable;
import '../../../../../components/ios/ios_theme.dart';

import '../../../../../utils/bar_animation.dart';

import '../../../../../components/common/view_border.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 'single' | 'range'
typedef SelectMode = String;

/// 多选顶栏：〔全选 / 取消全选〕〔已选择 N 首〕〔完成〕。批量操作在底部工具栏（见 MusicList）；
/// 「区间选择」放在工具栏的「⋯」里。
class MultipleModeBar extends StatefulWidget {
  final void Function(bool isAll) onSelectAll;
  final VoidCallback onExitSelectMode;
  final ValueListenable<int> selectedCount;
  const MultipleModeBar({
    super.key,
    required this.onSelectAll,
    required this.onExitSelectMode,
    required this.selectedCount,
  });
  @override
  State<MultipleModeBar> createState() => MultipleModeBarState();
}

class MultipleModeBarState extends State<MultipleModeBar>
    with SingleTickerProviderStateMixin {
  late final LegacyBarAnimation _anim;
  bool _visibleBar = true;
  bool _isSelectAll = false;

  void show() {
    _anim.show();
  }

  void setVisibleBar(bool visible) {
    if (_visibleBar == visible) return;
    setState(() => _visibleBar = visible);
    _anim.setOpacityAttached(visible);
  }
  void setIsSelectAll(bool isAll) => setState(() => _isSelectAll = isAll);

  void exitSelectMode() {
    _anim.hide();
    if (_isSelectAll) setState(() => _isSelectAll = false);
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
    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, child) => Opacity(
          opacity: _visibleBar ? _anim.opacity : 0,
          child: Transform.translate(
            offset: Offset(0, _anim.translateY),
            child: child,
          ),
        ),
        child: Container(
          decoration: BoxDecoration(
            border: MuseloViewBorder(
              density: View.of(context).devicePixelRatio,
              bottom: BorderSide(
                color: theme.tokens.border,
                width: 0.4,
              ),
            ),
          ),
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
    );
  }
}
