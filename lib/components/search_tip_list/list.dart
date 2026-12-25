import 'package:flutter/widgets.dart';
import '../glass/chrome_inset.dart';

/// 提示浮层内的滚动列表，由 [SearchTipListState] 通过 [SearchTipListViewState.setList] 更新数据。
///
/// 底部留出界面 chrome（迷你播放器 / 标签栏）的高度；滚动时不自动收起键盘。
class SearchTipListView<T> extends StatefulWidget {
  final Widget Function(BuildContext context, T item, int index) renderItem;
  final double? itemExtent;
  const SearchTipListView({super.key, required this.renderItem, this.itemExtent});
  @override
  State<SearchTipListView<T>> createState() => SearchTipListViewState<T>();
}

class SearchTipListViewState<T> extends State<SearchTipListView<T>> {
  List<T> _list = [];
  void setList(List<T> list) => setState(() => _list = list);

  @override
  Widget build(BuildContext context) => ListView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context)),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
        itemExtent: widget.itemExtent,
        itemCount: _list.length,
        itemBuilder: (context, i) => widget.renderItem(context, _list[i], i),
      );
}
