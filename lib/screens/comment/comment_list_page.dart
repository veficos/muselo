import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_map.dart' show legacySameValueZero;
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../../utils/legacy_string.dart' show legacyJsonNumber;
import '../../utils/music_sdk/index.dart';
import 'components/list.dart';
import 'utils.dart';
import '../../utils/frame.dart';

const _limit = 15;

bool _sameId(dynamic a, dynamic b) {
  if (a is num && b is num && a == 0 && b == 0) {
    return a.isNegative == b.isNegative;
  }
  return legacySameValueZero(a, b);
}

class CommentListPage extends StatefulWidget {
  final bool isHot;
  final MusicInfo musicInfo;
  final void Function(dynamic total) onUpdateTotal;

  /// 由评论页持有：页头随它的滚动距离收起。
  final ScrollController controller;

  /// 列表顶部留给页头（歌曲卡片 + 分段控件）的高度。
  final double topPadding;
  const CommentListPage({
    super.key,
    required this.isHot,
    required this.musicInfo,
    required this.onUpdateTotal,
    required this.controller,
    this.topPadding = 0,
  });
  @override
  State<CommentListPage> createState() => _CommentListPageState();
}

class _CommentListPageState extends State<CommentListPage>
    with AutomaticKeepAliveClientMixin {
  final _listKey = GlobalKey<CommentListState>();
  late dynamic _effectId;
  int _page = 1;
  dynamic _maxPage = 1;
  bool _isEnd = false;
  bool _isLoading = false;
  bool _isLoadError = false;

  Future<Map<String, dynamic>> _handleGetComment(
    MusicInfo musicInfo,
    int page,
  ) async {
    _isLoading = true;
    try {
      final info = widget.isHot
          ? await getHotComment(musicInfo, page, _limit)
          : await getNewComment(musicInfo, page, _limit);
      _page = page;
      _isLoading = false;
      _isLoadError = false;
      return info;
    } catch (err) {
      logCommentError(err);
      if (!isCommentCancellation(err)) {
        _isLoading = false;
        _isLoadError = true;
      }
      rethrow;
    }
  }

  void _updateStatus() {
    final l = _listKey.currentState;
    if (_isLoadError) {
      l?.setStatus('error');
    } else if (_isEnd) {
      l?.setStatus('end');
    } else if (!_isLoading) {
      l?.setStatus('idle');
    }
  }

  void _setMaxPage(Map<String, dynamic> info) {
    _maxPage = info.containsKey('maxPage') ? info['maxPage'] : double.nan;
  }

  void _handleLoadMore() {
    if (_isLoading || _isEnd) return;
    final list = _listKey.currentState?.getList() ?? [];
    final page = list.isNotEmpty ? _page + 1 : 1;
    _listKey.currentState?.setStatus('loading');
    _handleGetComment(widget.musicInfo, page)
        .then<void>((info) {
          _isEnd = page >= legacyJsonNumber(_maxPage);
          _listKey.currentState?.setList(
            filterList([
              ...(_listKey.currentState?.getList() ?? []),
              ...asMapList(info['comments']),
            ]),
          );
        })
        .catchError((_) {})
        .whenComplete(_updateStatus);
  }

  Future<void> _handleRefresh() async {
    final onUpdateTotal = widget.onUpdateTotal;
    _listKey.currentState?.setStatus('refreshing');
    try {
      final info = await _handleGetComment(widget.musicInfo, 1);
      final total = info['total'];
      _setMaxPage(info);
      onUpdateTotal(total);
      _isEnd = _maxPage == 1;
      _listKey.currentState?.setList(filterList(asMapList(info['comments'])));
    } catch (_) {}
    _updateStatus();
  }

  void _handleShowComment(MusicInfo musicInfo) {
    if (!legacyTruthy(legacyProperty(musicInfo, 'id')) ||
        musicSdk[musicInfo.source]?.comment == null)
      return;
    final onUpdateTotal = widget.onUpdateTotal;
    _page = 1;
    _maxPage = 1;
    _isEnd = false;
    _isLoading = false;
    _isLoadError = false;
    _listKey.currentState?.setList([]);
    _listKey.currentState?.setStatus('loading');
    _handleGetComment(musicInfo, 1)
        .then<void>((info) {
          final total = info['total'];
          _setMaxPage(info);
          onUpdateTotal(total);
          _isEnd = _maxPage == 1;
          Timer(const Duration(milliseconds: 300), () {
            _listKey.currentState?.setList(
              filterList(asMapList(info['comments'])),
            );
            Timer(const Duration(milliseconds: 300), _updateStatus);
          });
        })
        // 首屏加载失败时把列表切到错误状态（带重试），不要一直停在「加载中」。
        .catchError((_) {
          if (_isLoadError) _updateStatus();
        });
  }

  @override
  void initState() {
    super.initState();
    _effectId = legacyProperty(widget.musicInfo, 'id');
    requestLayoutFrame(() => _handleShowComment(widget.musicInfo));
  }

  @override
  void didUpdateWidget(covariant CommentListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final id = legacyProperty(widget.musicInfo, 'id');
    final changed = !_sameId(_effectId, id);
    _effectId = id;
    if (changed) {
      _handleShowComment(widget.musicInfo);
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return CommentList(
      key: _listKey,
      controller: widget.controller,
      topPadding: widget.topPadding,
      emptyText: i18n.t(widget.isHot ? 'comment_hot_empty' : 'comment_empty'),
      onLoadMore: _handleLoadMore,
      onRefresh: _handleRefresh,
    );
  }
}
