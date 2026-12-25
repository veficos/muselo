import '../../../../config/legacy_values.dart' show legacyTruthy;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'blank_view/index.dart';
import 'music_list.dart';
import 'songlist_list.dart';
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart';

/// 搜索页主体：在空白页（无关键词）、歌曲结果、歌单结果之间切换。
class SearchList extends StatefulWidget {
  final void Function(dynamic keyword) onSearch;
  const SearchList({super.key, required this.onSearch});
  @override
  State<SearchList> createState() => SearchListState();
}

class SearchListState extends State<SearchList> {
  dynamic _listType = 'music';
  bool _showBlankView = true;
  final _musicListKey = GlobalKey<SearchMusicListState>();
  final _songlistListKey = GlobalKey<SearchSonglistListState>();
  final _blankViewKey = GlobalKey<BlankViewState>();

  /// 有关键词时按 [type] 显示歌曲或歌单结果并加载；关键词为空时显示空白页。
  void loadList(dynamic text, dynamic source, dynamic type) {
    if (legacyTruthy(text)) {
      setState(() {
        _showBlankView = false;
        _listType = type;
      });
      requestAnimationFrame(() => _afterCommit(
        () {
          // 按本次类型选列表：刚从歌单切回歌曲时旧的歌单列表可能还没卸载，不能按「哪个还在」来选
          if (legacyJsonEqual(_listType, 'songlist')) {
            _songlistListKey.currentState?.loadList(text, source);
          } else {
            _musicListKey.currentState?.loadList(text, source);
          }
        },
      ));
    } else {
      setState(() => _showBlankView = true);
      requestAnimationFrame(() => _afterCommit(
        () => _blankViewKey.currentState?.show(source),
      ));
    }
  }

  /// 在 [loadList] 的 setState 之后、由 requestAnimationFrame 调用，此时 key 通常已指向新挂载的列表。
  /// 但这个回调在帧开始时执行，可能早于 Flutter 构建该子树；此时等待本帧结束再调用，
  /// 而不是丢掉这次调用（真机证据：audit/2026-11-18-claude-nav s35/s57/s62）。
  void _afterCommit(VoidCallback fn) {
    if (!mounted) return;
    final ready = _showBlankView
        ? _blankViewKey.currentState != null
        : legacyJsonEqual(_listType, 'songlist')
        ? _songlistListKey.currentState != null
        : _musicListKey.currentState != null;
    if (ready) {
      fn();
      return;
    }
    SchedulerBinding.instance.endOfFrame.then((_) {
      if (mounted) fn();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_showBlankView) {
      return BlankView(key: _blankViewKey, onSearch: widget.onSearch);
    }
    return legacyJsonEqual(_listType, 'songlist')
        ? SearchSonglistList(key: _songlistListKey)
        : SearchMusicList(key: _musicListKey);
  }
}
