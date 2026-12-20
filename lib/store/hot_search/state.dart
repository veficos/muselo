import 'package:flutter/foundation.dart';

import '../../config/global_data.dart' show muselo;
import '../../utils/music_sdk/index.dart' as music_sdk;

/// Muselo.OnlineSource | 'all'
typedef Source = String;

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

  /// 可用平台随平台源变化。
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
