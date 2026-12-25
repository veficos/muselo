import 'package:flutter/widgets.dart';

import '../../core/list.dart' as core_list;
import '../../event/app_event.dart';
import '../../event/state_event.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../utils/legacy_string.dart' show legacyString;
import 'state.dart';

// 播放列表、我的收藏的名称跟随当前语言，每次交给界面前重新填入。
List<Map<String, dynamic>> _withNames(List<Map<String, dynamic>> lists) {
  if (lists.length > 1) {
    lists[0]['name'] = i18n.t('list_name_default');
    lists[1]['name'] = i18n.t('list_name_love');
  }
  return lists;
}

/// 「我的列表」全部列表；列表变化或切换语言时重建。
class MyListsBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, List<Map<String, dynamic>> lists) builder;
  const MyListsBuilder({super.key, required this.builder});
  @override
  State<MyListsBuilder> createState() => _MyListsBuilderState();
}

class _MyListsBuilderState extends State<MyListsBuilder> {
  List<Map<String, dynamic>> _lists = _withNames(listState.allList);

  void _update(List<Map<String, dynamic>> lists) {
    if (mounted) setState(() => _lists = _withNames(lists));
  }

  void _handleConfigUpdate(List<String> keys, Map<String, dynamic> _) {
    if (!keys.contains('common.langId')) return;
    if (mounted) setState(() => _lists = _withNames([..._lists]));
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('mylistUpdated', _update);
    stateEvent.on('configUpdated', _handleConfigUpdate);
  }

  @override
  void dispose() {
    stateEvent.off('mylistUpdated', _update);
    stateEvent.off('configUpdated', _handleConfigUpdate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _lists);
}

/// 收藏页当前打开的列表 id；切换列表时重建。
class ActiveListIdBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, dynamic id) builder;
  const ActiveListIdBuilder({super.key, required this.builder});
  @override
  State<ActiveListIdBuilder> createState() => _ActiveListIdBuilderState();
}

class _ActiveListIdBuilderState extends State<ActiveListIdBuilder> {
  dynamic _id = listState.activeListId;
  void _update(dynamic id) {
    if (mounted) setState(() => _id = id);
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('mylistToggled', _update);
  }

  @override
  void dispose() {
    stateEvent.off('mylistToggled', _update);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _id);
}

/// 指定列表是否正在加载内容；状态变化时重建。
class ListFetchingBuilder extends StatefulWidget {
  final dynamic listId;
  final Widget Function(BuildContext context, bool fetching) builder;
  const ListFetchingBuilder({super.key, required this.listId, required this.builder});
  @override
  State<ListFetchingBuilder> createState() => _ListFetchingBuilderState();
}

class _ListFetchingBuilderState extends State<ListFetchingBuilder> {
  late bool _fetching = listState.fetchingListStatus[legacyString(widget.listId)] == true;
  void _update(Map<String, bool> status) {
    final s = status[legacyString(widget.listId)];
    if (s == null || s == _fetching) return;
    if (mounted) setState(() => _fetching = s);
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('fetchingListStatusUpdated', _update);
  }

  @override
  void dispose() {
    stateEvent.off('fetchingListStatusUpdated', _update);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _fetching);
}

/// 异步读取指定列表的歌曲，并在该列表歌曲变化（myListMusicUpdate）时重新读取；初始为空列表。
class ListMusicsBuilder extends StatefulWidget {
  final dynamic listId;
  final Widget Function(BuildContext context, List<MusicInfo> list) builder;
  const ListMusicsBuilder({super.key, required this.listId, required this.builder});
  @override
  State<ListMusicsBuilder> createState() => _ListMusicsBuilderState();
}

class _ListMusicsBuilderState extends State<ListMusicsBuilder> {
  List<MusicInfo> _list = const [];

  // 读取期间 listId 可能已改变，回来时核对，避免旧列表的结果覆盖新列表。
  void _load() {
    final id = widget.listId;
    core_list.getListMusics(id).then((list) {
      if (mounted && legacyString(widget.listId) == legacyString(id)) setState(() => _list = [...list]);
    });
  }

  void _handleChange(List<dynamic> ids) {
    if (ids.any((id) => legacyString(id) == legacyString(widget.listId))) _load();
  }

  @override
  void initState() {
    super.initState();
    appEvent.on('myListMusicUpdate', _handleChange);
    _load();
  }

  @override
  void didUpdateWidget(covariant ListMusicsBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (legacyString(oldWidget.listId) != legacyString(widget.listId)) _load();
  }

  @override
  void dispose() {
    appEvent.off('myListMusicUpdate', _handleChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _list);
}
