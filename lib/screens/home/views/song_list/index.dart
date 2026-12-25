import 'package:flutter/widgets.dart';

import '../../components/platform_source_empty.dart' show PlatformSourceGate;
import 'content.dart';
import 'tag_list/index.dart';

/// 首页（歌单）。歌单来自平台源，没有平台源时显示「还没有平台源」的空状态（导航标签照常保留）。
class SongList extends StatelessWidget {
  const SongList({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlatformSourceGate(
      navId: 'nav_songlist',
      child: Stack(children: [
        Positioned.fill(child: Content()),
        TagList(),
      ]),
    );
  }
}
