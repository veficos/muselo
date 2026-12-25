import '../../../../utils/music_sdk/index.dart' show waitPlatformSources;
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../components/glass/glass.dart';
import '../../../../config/global_data.dart' show muselo;

import '../../../../core/search/search.dart';
import '../../../../event/app_event.dart';
import '../../../../store/search/music/state.dart';
import '../../../../store/search/songlist/state.dart';
import '../../../../utils/data.dart';
import '../../../../utils/legacy_undefined.dart';
import '../../components/platform_source_empty.dart' show PlatformSourceGate;
import 'header_bar/index.dart';
import 'list.dart';
import 'tip_list.dart';

/// 搜索页。在线搜索由平台源提供；没有平台源时显示「还没有平台源」的空状态（导航标签照常保留）。
class Search extends StatelessWidget {
  const Search({super.key});
  @override
  Widget build(BuildContext context) => const PlatformSourceGate(navId: 'nav_search', child: _SearchView());
}

class _SearchView extends StatefulWidget {
  const _SearchView();
  @override
  State<_SearchView> createState() => _SearchState();
}

class _SearchState extends State<_SearchView> {
  final _headerBarKey = GlobalKey<HeaderBarState>();
  final _tipListKey = GlobalKey<TipListState>();
  final _listKey = GlobalKey<SearchListState>();
  final _edge = ScrollEdgeController();
  double _layoutHeight = 0;
  dynamic _source = 'kw';
  dynamic _searchType = 'music';
  Timer? _timeout;

  /// 最近一次提交搜索的关键词，切换平台或类型时按它重新搜索。
  /// 不能用 [searchState.searchText]：它会随输入联想（延迟 500ms）变成正在输入、尚未提交的文字。
  dynamic _keyword = '';

  void _handleTypeChange(String type) {
    _searchType = type;
    saveSearchSetting({'type': type});
    // 歌曲与歌单可搜的平台不同（如听友FM只有专辑），切换类型时换成该类型的平台列表
    _syncSourceList();
    _listKey.currentState?.loadList(_keyword, _source, type);
  }

  /// 按当前搜索类型刷新平台下拉列表；当前平台不在列表中时退回聚合搜索（all）。
  void _syncSourceList() {
    if (_searchType != 'music' && _searchType != 'songlist') return;
    final sources = [...(_searchType == 'songlist' ? searchSonglistState.sources : searchMusicState.sources)];
    if (!sources.contains(_source)) _source = 'all';
    _headerBarKey.currentState?.setSourceList(sources, _source);
  }

  /// 平台源增删后，可搜索的平台随之变化。
  void _handlePlatformRevision() {
    if (mounted) _syncSourceList();
  }

  @override
  void initState() {
    super.initState();
    // 可搜索的平台来自平台源，先等脚本初始化完再恢复上次的平台、类型与关键词
    waitPlatformSources().then((_) => getSearchSetting()).then((info) {
      if (!mounted) return;
      _source = legacyProperty(info, 'source');
      _searchType = legacyProperty(info, 'type');
      _syncSourceList();
      _keyword = searchState.searchText;
      _headerBarKey.currentState?.restoreText(_keyword);
      _listKey.currentState?.loadList(_keyword, _source, _searchType);
    });
    appEvent.on('searchTypeChanged', _handleTypeChange);
    muselo.platformRevision.addListener(_handlePlatformRevision);
  }

  @override
  void dispose() {
    appEvent.off('searchTypeChanged', _handleTypeChange);
    muselo.platformRevision.removeListener(_handlePlatformRevision);
    _timeout?.cancel();
    _edge.dispose();
    super.dispose();
  }

  void _handleSourceChange(String source) {
    _source = source;
    saveSearchSetting({'source': source});
    _listKey.currentState?.loadList(_keyword, source, _searchType);
  }

  void _handleTipSearch(String text) {
    Timer(
      const Duration(milliseconds: 500),
      () => _tipListKey.currentState?.search(text, _layoutHeight),
    );
  }

  // 联想列表延迟 500ms 显示，期间失焦则取消。
  void _handleHideTipList() {
    _timeout?.cancel();
    _timeout = null;
    _tipListKey.currentState?.hide();
  }

  // 提交搜索：记录关键词和历史，收起联想与键盘，按当前平台和类型加载结果。
  void _handleSearch(dynamic text) {
    _keyword = text;
    // 桌面顶栏可能在搜索页挂载前就提交搜索，此时列表还没建好：先记下关键词，
    // 页面初始化完成后按它搜索，而不会显示「请输入关键词」
    setSearchText(text);
    _handleHideTipList();
    _tipListKey.currentState?.search(text, _layoutHeight);
    _headerBarKey.currentState?.setText(text);
    _headerBarKey.currentState?.blur();
    addHistoryWord(text);
    _listKey.currentState?.loadList(text, _source, _searchType);
  }

  void _handleShowTipList() {
    _timeout?.cancel();
    _timeout = Timer(
      const Duration(milliseconds: 500),
      () => _tipListKey.currentState?.show(_layoutHeight),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScrollEdgeHeader(
          controller: _edge,
          child: HeaderBar(
            key: _headerBarKey,
            onSourceChange: _handleSourceChange,
            onTipSearch: _handleTipSearch,
            onSearch: _handleSearch,
            onHideTipList: _handleHideTipList,
            onShowTipList: _handleShowTipList,
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              _layoutHeight = constraints.maxHeight;
              return Stack(
                children: [
                  Positioned.fill(
                    child: ScrollEdgeBody(controller: _edge, child: SearchList(key: _listKey, onSearch: _handleSearch)),
                  ),
                  TipList(key: _tipListKey, onSearch: _handleSearch),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
