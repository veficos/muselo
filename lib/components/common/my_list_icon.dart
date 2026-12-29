import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../config/constant.dart';
import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';

/// 列表显示名：系统列表按当前语言翻译，自建列表用其 name。
String myListName(BuildContext context, Map<String, dynamic> item) => switch (item['id']) {
      ListIds.defaultList => context.t('list_name_default'),
      ListIds.love => context.t('list_name_love'),
      ListIds.temp => context.t('list_name_temp'),
      _ => item['name']?.toString() ?? '',
    };

/// 是否系统列表（播放列表、我的收藏、临时列表）。
bool isSystemListId(dynamic id) => id == ListIds.defaultList || id == ListIds.love || id == ListIds.temp;

/// 列表图标与图标块底色。
(IconData, Color) myListIcon(BuildContext context, dynamic id) => switch (id) {
      ListIds.love => (CupertinoIcons.heart_fill, context.theme.tokens.listLove),
      ListIds.defaultList => (CupertinoIcons.music_note_list, context.theme.tokens.listDefault),
      ListIds.temp => (CupertinoIcons.clock_fill, context.theme.tokens.listTemp),
      _ => (CupertinoIcons.music_albums_fill, context.theme.tokens.accentSolid),
    };

/// 列表的彩色圆角图标块（类似 iOS 设置页的图标），[size] 为设计尺寸。
class MyListIconTile extends StatelessWidget {
  final dynamic id;
  final double size;
  const MyListIconTile({super.key, required this.id, this.size = 29});
  @override
  Widget build(BuildContext context) {
    final (icon, color) = myListIcon(context, id);
    final tile = scaleSizeW(size);
    return Container(
      width: tile,
      height: tile,
      decoration: ShapeDecoration(
        color: color,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(tile * 0.24))),
      ),
      child: Icon(icon, size: tile * 0.58, color: context.theme.tokens.onArtwork),
    );
  }
}
