import 'package:flutter/widgets.dart';

import '../components/lyric_list.dart';

/// 横屏歌词区，使用横屏专用的歌词字号设置。
class Lyric extends StatelessWidget {
  const Lyric({super.key});
  @override
  Widget build(BuildContext context) => const LyricList(fontSizeSettingKey: 'playDetail.horizontal.style.lrcFontSize');
}
