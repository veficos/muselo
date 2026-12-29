import 'package:flutter/widgets.dart';

import 'list.dart';
import 'list_menu.dart';

export 'list.dart' show BoardsListStyle;

/// 榜单列表（横屏左栏或竖屏底部弹层），长按榜单弹出带预览的上下文菜单（播放、收藏为列表）。
///
/// 数据由父组件通过 [BoardsListState.setList] 推入。
class BoardsList extends StatefulWidget {
  final BoardsListStyle style;
  final void Function(String listId) onBoundChange;
  final void Function(String listId) onPlay;
  final void Function(String listId, String name) onCollect;
  const BoardsList({
    super.key,
    this.style = BoardsListStyle.sidebar,
    required this.onBoundChange,
    required this.onPlay,
    required this.onCollect,
  });
  @override
  State<BoardsList> createState() => BoardsListState();
}

/// [BoardsList] 的状态，父组件通过 GlobalKey 调用 [setList]。
class BoardsListState extends State<BoardsList> {
  final _listKey = GlobalKey<BoardsListViewState>();

  void setList(List<Map<String, dynamic>> list, String activeId) => _listKey.currentState?.setList(list, activeId);

  @override
  Widget build(BuildContext context) => BoardsListView(
        key: _listKey,
        style: widget.style,
        onBoundChange: widget.onBoundChange,
        onShowMenu: (id, name, rect) => showBoardMenu(
          context,
          BoardSelectInfo(id, name),
          anchor: rect,
          preview: rect == null ? null : BoardMenuPreview(name: name, width: rect.width),
          onPlay: (info) => widget.onPlay(info.listId),
          onCollect: (info) => widget.onCollect(info.listId, info.name),
        ),
      );
}
