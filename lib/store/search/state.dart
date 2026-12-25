import 'package:flutter/foundation.dart';

/// 搜索联想词：对应的输入文字、来源与联想结果。
class TipListInfo {
  dynamic text = '';
  String source = 'kw';
  List<dynamic> list = [];
}

/// 搜索页通用状态：搜索词、联想词与搜索历史；通过 SearchActions 修改。
class SearchStoreState extends ChangeNotifier {
  String tempSource = 'kw';
  dynamic searchText = '';
  final TipListInfo tipListInfo = TipListInfo();
  List<String> historyList = [];

  void notify() => notifyListeners();
}

final searchState = SearchStoreState();
