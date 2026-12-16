import 'package:flutter/widgets.dart';

import '../../../../../utils/data.dart';
import '../music_list.dart';
import 'left_bar.dart';

class LeaderboardHorizontal extends StatefulWidget {
  const LeaderboardHorizontal({super.key});
  @override
  State<LeaderboardHorizontal> createState() => _LeaderboardHorizontalState();
}

class _LeaderboardHorizontalState extends State<LeaderboardHorizontal> {
  final _leftBarKey = GlobalKey<LeftBarState>();
  final _musicListKey = GlobalKey<LeaderboardMusicListState>();

  void _handleChangeBound(String source, String id) {
    _musicListKey.currentState?.loadList(source, id);
    saveLeaderboardSetting({'source': source, 'boardId': id});
  }

  @override
  void initState() {
    super.initState();
    getLeaderboardSetting().then((s) {
      if (!mounted) return;
      final source = s['source']?.toString() ?? 'kw';
      final boardId = s['boardId']?.toString() ?? '';
      _leftBarKey.currentState?.setBound(source, boardId);
      _musicListKey.currentState?.loadList(source, boardId);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LeftBar(key: _leftBarKey, onChangeList: _handleChangeBound, parentWidth: constraints.maxWidth),
          Expanded(child: LeaderboardMusicList(key: _musicListKey)),
        ]),
      );
}
