import 'package:flutter/widgets.dart';

import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import 'list.dart';

export 'list.dart' show SonglistStatus;

class Songlist extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  const Songlist({super.key, required this.onRefresh, required this.onLoadMore});
  @override
  State<Songlist> createState() => SonglistState();
}

class SonglistState extends State<Songlist> {
  final _listKey = GlobalKey<SonglistListViewState>();

  void setList(List<Map<String, dynamic>> list, [bool showSource = false]) => _listKey.currentState?.setList(list, showSource);
  void setStatus(SonglistStatus val) => _listKey.currentState?.setStatus(val);

  void _handleOpenDetail(Map<String, dynamic> item, int index) {
    navigations.pushSonglistDetailScreen(commonState.componentIds['home'], item);
  }

  @override
  Widget build(BuildContext context) =>
      SonglistListView(key: _listKey, onRefresh: widget.onRefresh, onLoadMore: widget.onLoadMore, onOpenDetail: _handleOpenDetail);
}
