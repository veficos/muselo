import 'dart:async';

import '../config/legacy_values.dart' show legacyTruthy;
import '../models/types.dart';
import '../utils/data.dart' show setListUpdateTime;
import 'leaderboard.dart' as leaderboard;
import 'list.dart' show overwriteListMusics, setFetchingListStatus;
import 'songlist.dart' as songlist;

Future<List<MusicInfo>> _fetchList(
  String id,
  String source,
  String sourceListId,
) {
  setFetchingListStatus(id, true);

  Future<List<Map<String, dynamic>>> promise;
  if (RegExp(r'^board__').hasMatch(sourceListId)) {
    final bid = sourceListId.replaceFirst(RegExp(r'^board__'), '');
    promise = bid.isNotEmpty
        ? leaderboard.getListDetailAll(bid, true)
        : Future.error(Exception('id not defined: $sourceListId'));
  } else {
    promise = songlist.getListDetailAll(source, sourceListId, true);
  }
  return promise.whenComplete(() {
    setFetchingListStatus(id, false);
  });
}

/// 重新拉取在线来源（歌单或排行榜 `board__` 前缀）的全部歌曲，覆盖到该列表并记录更新时间
Future<void> syncSourceList(Map<String, dynamic> targetListInfo) async {
  final source = targetListInfo['source'];
  final sourceListId = targetListInfo['sourceListId'];
  if (!legacyTruthy(source) || !legacyTruthy(sourceListId)) return;
  final id = targetListInfo['id'].toString();
  final list = await _fetchList(id, source.toString(), sourceListId.toString());
  unawaited(overwriteListMusics(targetListInfo['id'].toString(), list));
  final now = DateTime.now().millisecondsSinceEpoch;
  unawaited(setListUpdateTime(targetListInfo['id'].toString(), now));
}
