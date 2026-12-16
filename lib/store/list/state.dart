import '../../config/constant.dart';

class ListStoreState {
  final Map<String, dynamic> defaultList = {'id': ListIds.defaultList, 'name': '播放列表'};
  final Map<String, dynamic> loveList = {'id': ListIds.love, 'name': '我的收藏'};
  final Map<String, dynamic> tempList = {'id': ListIds.temp, 'name': '临时列表', 'meta': <String, dynamic>{}};
  List<Map<String, dynamic>> userList = [];
  dynamic activeListId = '';
  late List<Map<String, dynamic>> allList = [defaultList, loveList];
  Map<String, dynamic> tempListMeta = {'id': ''};
  final Map<String, bool> fetchingListStatus = {};
}

final listState = ListStoreState();
