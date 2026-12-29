import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../config/constant.dart';
import '../../plugins/storage.dart';

// 搜索过的歌曲：在搜索结果里播放过的歌曲，最近的在前，按 id 去重。存整份 musicInfo，
// 以便在搜索页空白处直接再次播放。

/// 最多保留的歌曲数。
const int searchMusicHistoryMaxCount = 50;

/// 当前历史列表，界面监听它刷新。
final ValueNotifier<List<Map<String, dynamic>>> searchMusicHistory = ValueNotifier(const []);
bool _loaded = false;

/// 首次调用时从存储加载，之后直接返回内存中的列表。
Future<List<Map<String, dynamic>>> loadSearchMusicHistory() async {
  if (!_loaded) {
    _loaded = true;
    final raw = await getData<dynamic>(StorageDataPrefix.searchMusicHistory);
    if (raw is List) {
      searchMusicHistory.value = [
        for (final e in raw)
          if (e is Map && e['id'] != null) Map<String, dynamic>.from(e),
      ];
    }
  }
  return searchMusicHistory.value;
}

void _save(List<Map<String, dynamic>> list) {
  searchMusicHistory.value = list;
  saveData(StorageDataPrefix.searchMusicHistory, list);
}

/// 把歌曲加到最前面（已存在则移到最前），超出上限时丢弃最旧的。
Future<void> addSearchMusicHistory(Map<String, dynamic> musicInfo) async {
  final id = musicInfo['id'];
  if (id == null) return;
  final list = [...await loadSearchMusicHistory()]..removeWhere((m) => m['id'] == id);
  list.insert(0, Map<String, dynamic>.from(musicInfo));
  if (list.length > searchMusicHistoryMaxCount) list.removeRange(searchMusicHistoryMaxCount, list.length);
  _save(list);
}

/// 按 id 移除一首。
Future<void> removeSearchMusicHistory(dynamic id) async {
  final list = [...await loadSearchMusicHistory()]..removeWhere((m) => m['id'] == id);
  _save(list);
}

/// 清空历史。
Future<void> clearSearchMusicHistory() async {
  _loaded = true;
  _save(const []);
}
