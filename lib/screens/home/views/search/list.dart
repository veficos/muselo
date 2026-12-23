import '../../../../config/legacy_values.dart' show legacyTruthy;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'blank_view/index.dart';
import 'music_list.dart';
import 'songlist_list.dart';
import '../../../../utils/frame.dart';
import '../../../../utils/legacy_string.dart';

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

  void loadList(dynamic text, dynamic source, dynamic type) {
    if (legacyTruthy(text)) {
      setState(() {
        _showBlankView = false;
        _listType = type;
      });
      requestAnimationFrame(() => _afterCommit(
        () {
          // 按本次的类型选列表：刚从歌单切回歌曲时旧的歌单列表可能还没卸载，不能按谁还在来选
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

  /// Called from a RAF scheduled right after the setState above, so the key
  /// usually already points at the newly mounted list. The RAF runs at the
  /// start of a frame and can arrive before Flutter builds that subtree;
  /// in that case wait for the pending Flutter frame instead of dropping the
  /// call (device evidence: audit/2026-11-18-claude-nav s35/s57/s62).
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
