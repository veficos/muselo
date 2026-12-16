import 'package:flutter/widgets.dart';
import '../glass/chrome_inset.dart';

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
