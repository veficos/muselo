import 'package:flutter/widgets.dart';

import 'active_list_name.dart';
import 'source_selector.dart';

/// 竖屏排行榜的顶部：榜单名大标题加平台选择条。
class LeaderboardHeaderBar extends StatefulWidget {
  final VoidCallback onShowBound;
  final void Function(String source) onSourceChange;
  final VoidCallback onPlay;
  final void Function(Rect? anchor) onMore;
  final VoidCallback onCollect;
  const LeaderboardHeaderBar({
    super.key,
    required this.onShowBound,
    required this.onSourceChange,
    required this.onPlay,
    required this.onMore,
    required this.onCollect,
  });
  @override
  State<LeaderboardHeaderBar> createState() => LeaderboardHeaderBarState();
}

class LeaderboardHeaderBarState extends State<LeaderboardHeaderBar> {
  final _nameKey = GlobalKey<ActiveListNameState>();
  final _sourceKey = GlobalKey<LeaderboardSourceSelectorState>();

  /// 同步显示当前平台与榜单。
  void setBound(String source, String id, String name) {
    _sourceKey.currentState?.setSource(source);
    _nameKey.currentState?.setBound(id, name);
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ActiveListName(key: _nameKey, onShowBound: widget.onShowBound, onPlay: widget.onPlay, onMore: widget.onMore, onCollect: widget.onCollect),
      LeaderboardSourceSelector(key: _sourceKey, onSourceChange: widget.onSourceChange),
    ]);
  }
}
