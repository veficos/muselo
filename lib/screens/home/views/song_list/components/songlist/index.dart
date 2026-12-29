import 'package:flutter/widgets.dart';

import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import 'list.dart';

export 'list.dart' show SonglistStatus;

/// 歌单网格：包装 [SonglistListView]，点击歌单推入歌单详情页。对外通过 State 的 setList / setStatus 更新。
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
