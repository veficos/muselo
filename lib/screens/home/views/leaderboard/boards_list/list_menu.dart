import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../vertical/header_bar/active_list_name.dart' show ChartIconTile;

/// 菜单操作针对的榜单。
class BoardSelectInfo {
  final String listId;
  final String name;
  const BoardSelectInfo(this.listId, this.name);
}

/// 单个榜单的菜单（长按榜单行）：「播放」「收藏为列表」。同时给了 [preview] 和 [anchor] 时以上下文菜单展示，
/// 否则为下拉菜单。
Future<void> showBoardMenu(
  BuildContext context,
  BoardSelectInfo info, {
  Rect? anchor,
  Widget? preview,
  required void Function(BoardSelectInfo) onPlay,
  required void Function(BoardSelectInfo) onCollect,
}) async {
  final sections = [
    IosMenuSection([IosMenuItem('play', i18n.t('play'), icon: CupertinoIcons.play)]),
    IosMenuSection([IosMenuItem('collect', i18n.t('leaderboard_save_as_list'), icon: CupertinoIcons.folder_badge_plus)]),
  ];
  final action = preview != null && anchor != null
      ? await showIosContextMenu<String>(context: context, sections: sections, anchor: anchor, preview: preview)
      : await showIosPullDownMenu<String>(context: context, sections: sections, anchor: anchor);
  switch (action) {
    case 'play':
      onPlay(info);
    case 'collect':
      onCollect(info);
  }
}

/// 上下文菜单里的榜单预览：排行榜图标块加榜单名，宽度与被长按的行一致。
class BoardMenuPreview extends StatelessWidget {
  final String name;
  final double width;
  const BoardMenuPreview({super.key, required this.name, required this.width});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: Padding(
          // 预览与被长按的行同高（约 44pt），图标块用 28pt 才放得下。
          padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md, vertical: scaleSizeH(6)),
          child: Row(children: [
            const ChartIconTile(size: 28),
            SizedBox(width: MuseloSpace.md),
            Expanded(child: MuseloText(name, size: MuseloType.ptBody, numberOfLines: 2, color: context.theme.tokens.label)),
          ]),
        ),
      );
}
