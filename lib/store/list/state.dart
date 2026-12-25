import '../../config/constant.dart';

/// 「我的列表」状态（单例 [listState]）：内置的播放列表、我的收藏、临时列表与用户自建列表。
/// 通过 action.dart 中的函数修改以便广播事件。
class ListStoreState {
  final Map<String, dynamic> defaultList = {'id': ListIds.defaultList, 'name': '播放列表'};
  final Map<String, dynamic> loveList = {'id': ListIds.love, 'name': '我的收藏'};
  final Map<String, dynamic> tempList = {'id': ListIds.temp, 'name': '临时列表', 'meta': <String, dynamic>{}};
  List<Map<String, dynamic>> userList = [];
  dynamic activeListId = '';
  /// 收藏页展示的全部列表：播放列表、我的收藏，再接用户列表（不含临时列表）。
  late List<Map<String, dynamic>> allList = [defaultList, loveList];
  Map<String, dynamic> tempListMeta = {'id': ''};
  final Map<String, bool> fetchingListStatus = {};
}

final listState = ListStoreState();
