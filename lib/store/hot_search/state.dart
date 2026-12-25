import 'package:flutter/foundation.dart';

import '../../config/global_data.dart' show muselo;
import '../../utils/music_sdk/index.dart' as music_sdk;

/// 平台 id，或表示聚合结果的 'all'。
typedef Source = String;

/// 热搜状态：支持热搜的平台列表（末尾固定为 'all'）与各平台的热词缓存。
/// 平台源变化（platformRevision）时刷新平台列表并通知监听者。
class HotSearchStoreState extends ChangeNotifier {
  final List<Source> sources = [];
  final Map<Source, List<dynamic>> sourceList = {'all': []};

  HotSearchStoreState() {
    _refreshSources();
    muselo.platformRevision.addListener(() {
      _refreshSources();
      notifyListeners();
    });
  }

  /// 按当前平台源重建支持热搜的平台列表；已缓存的热词保留。
  void _refreshSources() {
    sources.clear();
    for (final source in music_sdk.sources) {
      if (music_sdk.musicSdk[source.id]?.hotSearch == null) continue;
      sources.add(source.id);
      sourceList[source.id] ??= [];
    }
    sources.add('all');
  }

  void notify() => notifyListeners();
}

final hotSearchState = HotSearchStoreState();
