import 'package:flutter/widgets.dart';

/// 向歌单详情页的子组件提供当前歌单信息。
class ListInfoScope extends InheritedWidget {
  final Map<String, dynamic> info;
  const ListInfoScope({super.key, required this.info, required super.child});
  @override
  bool updateShouldNotify(ListInfoScope oldWidget) => oldWidget.info != info;
}

/// 读取最近的 [ListInfoScope] 提供的歌单信息并建立依赖；不在歌单详情页内时返回空的默认值。
Map<String, dynamic> useListInfo(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<ListInfoScope>()?.info ?? const {'id': '', 'author': '', 'name': '', 'source': 'kw'};
