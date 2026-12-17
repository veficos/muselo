import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_theme.dart';

import '../../../../../utils/bar_animation.dart';

import '../../../../../components/common/view_border.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/input.dart';
import '../../../../../components/common/text.dart';
import '../../../components/search_field.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../config/legacy_values.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/frame.dart';
import '../../../../../theme/tokens/tokens.dart';

class ListSearchBar extends StatefulWidget {
  final void Function(String keyword) onSearch;
  final VoidCallback onExitSearch;
  const ListSearchBar({
    super.key,
    required this.onSearch,
    required this.onExitSearch,
  });
  @override
  State<ListSearchBar> createState() => ListSearchBarState();
}

class ListSearchBarState extends State<ListSearchBar>
    with SingleTickerProviderStateMixin {
  late final LegacyBarAnimation _anim;
  final _inputKey = GlobalKey<MuseloInputState>();
  final _controller = TextEditingController();

  void _clear() {
    _controller.clear();
    widget.onSearch('');
  }

  void show() {
    _anim.show();
    requestAnimationFrameWhenMounted(_inputKey, () => _inputKey.currentState?.focus());
  }

  void hide() => _anim.hide();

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
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _anim.commitView();
    if (!_anim.rendered) return const SizedBox.shrink();
    final theme = context.theme;
    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, child) => Opacity(
          opacity: _anim.opacity,
          child: Transform.translate(
            offset: Offset(0, _anim.translateY),
            child: child,
          ),
        ),
        child: Container(
          padding: EdgeInsetsDirectional.only(start: IosMetrics.groupInset),
          decoration: BoxDecoration(
            border: MuseloViewBorder(
              density: View.of(context).devicePixelRatio,
              bottom: BorderSide(
                color: theme.tokens.separator,
                width: 0.4,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Center(
                  // 桌面：Esc 退出列表内搜索（与「取消」相同）。
                  child: CallbackShortcuts(
                    bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onExitSearch},
                    child: HomeSearchField(
                      inputKey: _inputKey,
                      controller: _controller,
                      onChangeText: (text) => widget.onSearch(legacyTrim(text)),
                      placeholder: context.t('list_search_placeholder'),
                      onClear: _clear,
                    ),
                  ),
                ),
              ),
              MuseloTouchableOpacity(
                activeOpacity: 0.4,
                onPress: widget.onExitSearch,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: MuseloSpace.md, end: MuseloSpace.gutter),
                  child: SizedBox(
                    height: double.infinity,
                    child: Center(
                      child: MuseloText(
                        context.t('list_select_cancel'),
                        size: IosType.ptBody,
                        color: IosColors.tint(theme),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
