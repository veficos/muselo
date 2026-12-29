import 'package:flutter/widgets.dart';

import '../components/lyric_list.dart';

/// 竖屏歌词页，使用竖屏专用的歌词字号设置。
class Lyric extends StatelessWidget {
  const Lyric({super.key});
  @override
  Widget build(BuildContext context) => const LyricList(fontSizeSettingKey: 'playDetail.vertical.style.lrcFontSize');
}
