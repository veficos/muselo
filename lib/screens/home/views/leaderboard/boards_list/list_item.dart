import 'package:flutter/widgets.dart';
import '../../../../../desktop/shell/controls.dart' show DesktopHoverRegion;
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';

/// 榜单列表的外观：sheet 为弹层中的分组列表，sidebar 为侧栏列表。
enum BoardsListStyle { sheet, sidebar }

/// 一个榜单行。轻点切换到该榜单；长按（桌面为右键）弹出该榜单的上下文菜单（播放、收藏为列表）。
///
/// 行内不放「⋯」按钮：每行一个强调色按钮会盖过榜单名本身。
class BoardListItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final String activeId;
  final BoardsListStyle style;

  /// 长按时调用，参数含整行的屏幕矩形（上下文菜单的预览位置）。
  final void Function(String id, String name, Rect? rowRect) onShowMenu;
  final void Function(Map<String, dynamic> item) onBoundChange;
  const BoardListItem({
    super.key,
    required this.item,
    required this.activeId,
    required this.style,
    required this.onShowMenu,
    required this.onBoundChange,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final name = item['name'].toString();
    final active = activeId == item['id'].toString();
    return Builder(builder: (rowContext) {
      void longPress() {
        IosHaptics.medium();
        onShowMenu(item['id'].toString(), name, iosMenuAnchorOf(rowContext));
      }

      if (style == BoardsListStyle.sheet) {
        return Semantics(
          selected: active,
          child: GestureDetector(
            onLongPress: longPress,
            // IosRow 自带轻触反馈与触感，这里不再另加。
            child: IosRow(title: name, checked: active, onTap: () => onBoundChange(item)),
          ),
        );
      }

      if (isDesktopPlatform) {
        // 桌面端与窗口侧边栏一致：30pt 高的来源列表行，悬停浅底、选中实底；右键弹出榜单菜单。
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          child: DesktopHoverRegion(
            onTap: () => onBoundChange(item),
            onSecondaryTap: longPress,
            semanticLabel: name,
            builder: (context, hover) => Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: AlignmentDirectional.centerStart,
              decoration: BoxDecoration(
                color: active ? theme.tokens.glassSelection : hover ? theme.tokens.highlight : null,
                borderRadius: BorderRadius.circular(7),
              ),
              child: MuseloText(name, size: 14, numberOfLines: 1, fontWeight: active ? MuseloType.semibold : null, color: theme.tokens.label),
            ),
          ),
        );
      }
      return Semantics(
        button: true,
        selected: active,
        child: MuseloTouchableOpacity(
          activeOpacity: 0.6,
          onPress: () {
            IosHaptics.selection();
            onBoundChange(item);
          },
          onLongPress: longPress,
          child: Container(
            margin: EdgeInsets.symmetric(horizontal: MuseloSpace.sm, vertical: scaleSizeH(1)),
            padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md, vertical: MuseloSpace.sm + 2),
            decoration: active
                ? ShapeDecoration(
                    color: theme.tokens.selectedBackground,
                    shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10)))),
                  )
                : null,
            child: MuseloText(
              name,
              size: IosType.ptSubhead,
              numberOfLines: 1,
              fontWeight: active ? MuseloType.semibold : null,
              color: active ? IosColors.tint(theme) : IosColors.label(theme),
            ),
          ),
        ),
      );
    });
  }
}
