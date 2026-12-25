import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../../components/glass/chrome_inset.dart';
import '../../../../components/glass/glass.dart';

import '../../../../store/songlist/state.dart';
import '../../../../utils/data.dart';
import '../../../../utils/music_sdk/index.dart' show musicSdk;
import '../../../../utils/music_sdk/songlist_filter.dart' show filterTagName;
import 'header_bar/index.dart';
import 'list.dart';

class Content extends StatefulWidget {
  const Content({super.key});
  @override
  State<Content> createState() => _ContentState();
}

class _ContentState extends State<Content> {
  final _headerBarKey = GlobalKey<HeaderBarState>();
  final _listKey = GlobalKey<SongListListState>();
  String _source = 'kw';
  String _sortId = '5';
  String _tagId = '';

  /// 顶栏实际高度：排序一行可能隐藏（平台只有一种排序，或显示数量设为 0），所以按布局结果测量。
  double _headerHeight = 0;

  /// 列表是否已经滚到顶栏下面：决定顶栏材质是否显现。
  bool _scrolled = false;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final scrolled = n.metrics.pixels > 0.5;
    if (scrolled != _scrolled && mounted) setState(() => _scrolled = scrolled);
    return false;
  }

  void _onHeaderSize(Size size) {
    if (!mounted || size.height == _headerHeight) return;
    setState(() => _headerHeight = size.height);
  }

  /// 本次启动后是否已打开过首页歌单：第一次打开用第一个平台，之后沿用本次切换过的平台。
  static bool _opened = false;

  /// 已读出保存的歌单设置；[_loadedSource] 为已加载列表的平台（平台源还没初始化完时为 null）。
  Map<String, dynamic>? _setting;
  String? _loadedSource;

  @override
  void initState() {
    super.initState();
    songlistState.addListener(_syncSources);
    getSongListSetting().then((info) {
      if (!mounted) return;
      _setting = info;
      _source = info['source']?.toString() ?? 'kw';
      _sortId = info['sortId']?.toString() ?? '';
      _tagId = info['tagId']?.toString() ?? '';
      _syncSources();
    });
  }

  @override
  void dispose() {
    songlistState.removeListener(_syncSources);
    super.dispose();
  }

  /// 可用平台来自平台源：启动时脚本初始化完才有。每次启动后第一次打开、或保存的平台没有平台源提供时用第一个平台。
  void _syncSources() {
    final info = _setting;
    final sources = songlistState.sources;
    if (info == null || sources.isEmpty || !mounted) return;
    if (_loadedSource != null && sources.contains(_loadedSource)) return;
    var tagName = info['tagName']?.toString() ?? '';
    final launch = !_opened;
    _opened = true;
    if (!sources.contains(_source) || (launch && _source != sources.first)) {
      _source = sources.first;
      _tagId = '';
      tagName = '';
    }
    // 平台的排序改过（例如听友FM 由榜单改为有声小说 / 评书）时，保存的排序已失效，改用第一个
    final sorts = songlistState.sortList[_source] ?? const <Map<String, dynamic>>[];
    if (sorts.isNotEmpty && !sorts.any((s) => s['id'].toString() == _sortId)) _sortId = sorts.first['id'].toString();
    songlistActiveSortId.value = _sortId;
    if (_source != info['source']?.toString()) {
      saveSongListSetting({'sortId': _sortId, 'source': _source, 'tagId': _tagId, 'tagName': tagName});
    }
    _loadedSource = _source;
    _headerBarKey.currentState?.setSource(_source, _sortId, tagName, _tagId);
    _listKey.currentState?.loadList(_source, _sortId, _tagId);
  }

  void _handleSortChange(String id) {
    _sortId = id;
    songlistActiveSortId.value = id;
    // 多条件筛选的平台：去掉新排序下无效的分类（例如从有声小说切到评书时去掉小说类型）
    final api = musicSdk[_source]?.songList;
    if (api != null && api.multiSelectTagGroups != null) {
      final tagId = api.normalizeTagId(id, _tagId);
      if (tagId != _tagId) {
        _tagId = tagId;
        final name = filterTagName(songlistState.tags[_source], tagId);
        saveSongListSetting({'tagName': name, 'tagId': tagId});
        _headerBarKey.currentState?.setSource(_source, id, name, tagId);
      }
    }
    saveSongListSetting({'sortId': id});
    _listKey.currentState?.loadList(_source, id, _tagId);
  }

  void _handleTagChange(String name, String id) {
    _tagId = id;
    saveSongListSetting({'tagName': name, 'tagId': id});
    _listKey.currentState?.loadList(_source, _sortId, id);
  }

  void _handleSourceChange(String source) {
    _source = source;
    _loadedSource = source;
    _tagId = '';
    _sortId = songlistState.sortList[source]!.first['id'].toString();
    songlistActiveSortId.value = _sortId;
    saveSongListSetting({'sortId': _sortId, 'source': source, 'tagId': '', 'tagName': ''});
    _headerBarKey.currentState?.setSource(source, _sortId, '', _tagId);
    _listKey.currentState?.loadList(source, _sortId, _tagId);
  }

  /// 顶栏浮在列表上方：静止在顶部时透明，列表滚到下面时才淡入模糊材质与渐隐边缘（iOS 滚动边缘效果）。
  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ChromeTopInset(top: _headerHeight, child: SongListList(key: _listKey)),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: _SizeReporter(
          onSize: _onHeaderSize,
          child: GlassScrollEdgeBar(
            scrolled: _scrolled,
            child: HeaderBar(key: _headerBarKey, onSortChange: _handleSortChange, onTagChange: _handleTagChange, onSourceChange: _handleSourceChange),
          ),
        ),
      ),
    ]);
  }
}

class _SizeReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSize;
  const _SizeReporter({required this.onSize, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _SizeReporterBox(onSize);
  @override
  void updateRenderObject(BuildContext context, covariant _SizeReporterBox renderObject) => renderObject.onSize = onSize;
}

class _SizeReporterBox extends RenderProxyBox {
  ValueChanged<Size> onSize;
  Size? _last;
  _SizeReporterBox(this.onSize);
  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    final measured = size;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached) onSize(measured);
    });
  }
}
