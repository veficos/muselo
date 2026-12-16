import 'package:flutter/widgets.dart';

import 'content.dart';
import 'tag_list/index.dart';

class SongList extends StatelessWidget {
  const SongList({super.key});

  @override
  Widget build(BuildContext context) {
    return const Stack(children: [
      Positioned.fill(child: Content()),
      TagList(),
    ]);
  }
}
