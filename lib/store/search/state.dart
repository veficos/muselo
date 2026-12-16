import 'package:flutter/foundation.dart';

class TipListInfo {
  dynamic text = '';
  String source = 'kw';
  List<dynamic> list = [];
}

class SearchStoreState extends ChangeNotifier {
  String tempSource = 'kw';
  dynamic searchText = '';
  final TipListInfo tipListInfo = TipListInfo();
  List<String> historyList = [];

  void notify() => notifyListeners();
}

final searchState = SearchStoreState();
