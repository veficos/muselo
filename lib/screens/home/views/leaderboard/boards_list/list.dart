import 'package:flutter/widgets.dart';

import '../../../../../components/glass/chrome_inset.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../theme/tokens/tokens.dart';
import 'list_item.dart';

export 'list_item.dart' show BoardsListStyle;

/// 榜单列表视图。sheet 样式为 iOS 分组列表（带勾选），sidebar 样式为侧栏列表，底部为浮动底栏留出空间。
class BoardsListView extends StatefulWidget {
  final BoardsListStyle style;
  final void Function(String listId) onBoundChange;

  /// 长按（桌面为右键）某个榜单时调用，[rowRect] 为该行的屏幕矩形。
  final void Function(String listId, String name, Rect? rowRect) onShowMenu;

  /// 初始数据。弹层里的列表是懒挂载的，挂载前调用 setList 无处可去，所以由父组件通过构造参数传入。
  final List<Map<String, dynamic>>? initialList;
  final String? initialActiveId;
  const BoardsListView({
    super.key,
    required this.style,
    this.initialList,
    this.initialActiveId,
    required this.onBoundChange,
    required this.onShowMenu,
  });
  @override
  State<BoardsListView> createState() => BoardsListViewState();
}

/// [BoardsListView] 的状态；点选榜单时先本地更新选中项再回调。
class BoardsListViewState extends State<BoardsListView> {
  String _activeId = '';
  List<Map<String, dynamic>> _list = [];

  @override
  void initState() {
    super.initState();
    _list = widget.initialList ?? const [];
    _activeId = widget.initialActiveId ?? '';
  }

  @override
  void didUpdateWidget(covariant BoardsListView old) {
    super.didUpdateWidget(old);
    if (!identical(old.initialList, widget.initialList) || old.initialActiveId != widget.initialActiveId) {
      _list = widget.initialList ?? _list;
      _activeId = widget.initialActiveId ?? _activeId;
    }
  }

  void setList(List<Map<String, dynamic>> list, String activeId) {
    if (!mounted) return;
    setState(() {
      _list = list;
      _activeId = activeId;
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (var i = 0; i < _list.length; i++)
        BoardListItem(
          key: ValueKey(_list[i]['id']),
          item: _list[i],
          style: widget.style,
          activeId: _activeId,
          onShowMenu: widget.onShowMenu,
          onBoundChange: (item) {
            if (mounted) setState(() => _activeId = item['id'].toString());
            widget.onBoundChange(item['id'].toString());
          },
        ),
    ];
    if (widget.style == BoardsListStyle.sheet) {
      return ListView(
        shrinkWrap: true,
        padding: EdgeInsets.only(top: MuseloSpace.xs, bottom: MuseloSpace.md),
        children: [if (rows.isNotEmpty) IosSection(children: rows)],
      );
    }
    return ListView(
      padding: EdgeInsets.only(top: MuseloSpace.xs),
      children: [...rows, const ChromeBottomSpacer()],
    );
  }
}
