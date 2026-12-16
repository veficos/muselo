import 'package:flutter/widgets.dart';

import '../components/lyric_list.dart';

class Lyric extends StatelessWidget {
  const Lyric({super.key});
  @override
  Widget build(BuildContext context) => const LyricList(fontSizeSettingKey: 'playDetail.horizontal.style.lrcFontSize');
}
