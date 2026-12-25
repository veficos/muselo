import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class _RowKey extends ValueKey<String> {
  const _RowKey(super.value);
}

/// 按行 key 建子项的委托：列表增删、重排后，行状态跟随数据而不是位置。
SliverChildBuilderDelegate keyedRowsDelegate({
  required List<String> rowKeys,
  required IndexedWidgetBuilder itemBuilder,
}) {
  final indices = {for (var i = 0; i < rowKeys.length; i++) rowKeys[i]: i};
  return SliverChildBuilderDelegate(
    (context, i) => KeyedSubtree(
      key: _RowKey(rowKeys[i]),
      child: itemBuilder(context, i),
    ),
    findChildIndexCallback: (key) => key is _RowKey ? indices[key.value] : null,
    childCount: rowKeys.length,
    addAutomaticKeepAlives: false,
  );
}

/// 多列时一行的 key 由该行各项的 id 拼成。
List<String> rowKeysOf(List<Map<String, dynamic>> items, int columns) => [
  for (var i = 0; i < items.length; i += columns)
    [
      for (var j = i; j < math.min(i + columns, items.length); j++)
        items[j]['id'],
    ].join(':'),
];

/// 定高行列表（Flutter 自带按视口懒加载）；滚动到第 n 行即 `controller.jumpTo(n * extent)`。
class KeyedRowsListView extends ListView {
  KeyedRowsListView({
    super.key,
    super.controller,
    super.padding,
    super.physics,
    required double extent,
    required List<String> rowKeys,
    required IndexedWidgetBuilder itemBuilder,
  }) : super.custom(
         itemExtent: extent,
         childrenDelegate: keyedRowsDelegate(rowKeys: rowKeys, itemBuilder: itemBuilder),
       );
}
