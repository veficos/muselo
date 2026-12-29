import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_states.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/songlist.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../models/types.dart';
import '../../../../../store/songlist/pinned_tags.dart';
import '../../../../../store/songlist/state.dart' show songlistActiveSortId, songlistMultiSelectGroups;
import '../../../../../utils/music_sdk/songlist_filter.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../../../components/search_field.dart';
import 'tag_group.dart';

/// 一个分类分组；[sortId] 不为 null 的分组只在该排序下显示。
typedef _Group = ({String name, List<Map<String, dynamic>> list, bool hot, String? sortId});

/// 「全部分类」面板内容：搜索、首页分类（可编辑）与平台的全部分类分组。
class TagListView extends StatefulWidget {
  final void Function(String name, String id) onTagChange;

  /// 多条件筛选的平台切换了一个筛选标签：面板保持打开，便于继续组合。
  final void Function(String name, String id) onFilterChange;
  const TagListView({super.key, required this.onTagChange, required this.onFilterChange});
  @override
  State<TagListView> createState() => TagListViewState();
}

class TagListViewState extends State<TagListView> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  String _activeId = '';
  String _source = '';
  String _loadedSource = '';
  bool _loading = false;
  bool _failed = false;
  bool _editing = false;
  List<_Group> _groups = [];
  Map<String, dynamic>? _tagInfo;
  String _query = '';

  Set<String>? get _multiGroups => songlistMultiSelectGroups(_source);

  bool _chipActive(String id) {
    if (_multiGroups == null || id.isEmpty) return _activeId == id;
    return filterTagActive(_activeId, id);
  }

  /// 选择分类；多条件筛选的平台上轻点即切换该标签，面板不关闭。
  void _choose(String name, String id) {
    final multi = _multiGroups;
    if (multi == null || id.isEmpty) {
      widget.onTagChange(name, id);
      return;
    }
    IosHaptics.selection();
    final next = toggleFilterTag(_activeId, id, multi);
    setState(() => _activeId = next);
    widget.onFilterChange(filterTagName(_tagInfo, next, name), next);
  }

  /// 打开面板时调用：清空搜索、滚回顶部并定位当前分类 [id]；平台变化或上次失败时重新拉取分类。
  /// [edit] 为 true 时直接进入「首页分类」编辑状态（来自顶栏「⋯ › 编辑首页分类」）。
  void loadTag(String source, String id, [bool edit = false]) {
    if (_search.text.isNotEmpty) _search.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _activeId = id;
      _query = '';
      _editing = edit;
      if (source != _source) _source = source;
    });
    if (source != _loadedSource || _failed) _fetch(source);
  }

  // 拉取平台分类：第一组为热门，其后是各分类组；切换平台后晚到的结果会被丢弃。
  void _fetch(String source) {
    setState(() {
      _source = source;
      _loading = true;
      _failed = false;
      if (source != _loadedSource) _groups = [];
    });
    getTags(source).then((tagInfo) {
      if (!mounted || _source != source) return;
      setState(() {
        _loadedSource = source;
        _loading = false;
        _tagInfo = tagInfo;
        _groups = [
          (name: i18n.t('songlist_tag_hot'), list: asMapList(tagInfo['hotTag']), hot: true, sortId: null),
          for (final t in asMapList(tagInfo['tags']))
            (name: t['name']?.toString() ?? '', list: asMapList(t['list']), hot: false, sortId: t['sortId']?.toString()),
        ].where((g) => g.list.isNotEmpty).toList();
      });
    }).catchError((Object _) {
      if (!mounted || _source != source) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    });
  }

  void _onPinnedChanged() {
    if (mounted) setState(() {});
  }

  List<PinnedTag> get _hotTags => [
        for (final g in _groups.where((g) => g.hot))
          for (final t in g.list)
            if ((t['id']?.toString() ?? '').isNotEmpty) (id: t['id'].toString(), name: t['name']?.toString() ?? ''),
      ];

  /// 当前显示在首页分类栏的标签（与 header_bar/tag 的规则一致）。
  List<PinnedTag> get _homeTags {
    final tags = customTagsOf(_source) ?? _hotTags;
    // 多条件筛选的平台只保留新格式（`组:值`）的标签：旧版本固定到首页的分类 id 已失效
    return _multiGroups == null ? tags : [for (final t in tags) if (filterGroupOf(t.id).isNotEmpty) t];
  }

  // 把分类加入或移出首页分类（写入自定义列表）。
  void _toggleHome(String id, String name) {
    IosHaptics.selection();
    final home = _homeTags;
    setCustomTags(_source, home.any((t) => t.id == id) ? [for (final t in home) if (t.id != id) t] : [...home, (id: id, name: name)]);
  }

  void _setEditing(bool editing) {
    setState(() => _editing = editing);
  }

  // 当前排序下可见的分组，并按搜索词过滤（只保留名称包含搜索词的标签）。
  List<_Group> get _visibleGroups {
    final sortId = songlistActiveSortId.value;
    final groups = [for (final g in _groups) if (g.sortId == null || g.sortId == sortId) g];
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return groups;
    return [
      for (final g in groups)
        (
          name: g.name,
          list: g.list.where((t) => (t['id']?.toString() ?? '').isNotEmpty && (t['name']?.toString() ?? '').toLowerCase().contains(q)).toList(),
          hot: g.hot,
          sortId: g.sortId,
        ),
    ].where((g) => g.list.isNotEmpty).toList();
  }

  @override
  void initState() {
    super.initState();
    pinnedTagsRevision.addListener(_onPinnedChanged);
    ensurePinnedTagsLoaded();
  }

  @override
  void dispose() {
    pinnedTagsRevision.removeListener(_onPinnedChanged);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 第一组「首页分类」：浏览时是「默认」+ 首页标签，可直接选；编辑时每个标签带红色 −，自定义过还可恢复默认。
  Widget _homeGroup(BuildContext context) {
    final home = _homeTags;
    final customized = customTagsOf(_source) != null;
    return TagGroup(
      key: const ValueKey('home'),
      name: context.t('songlist_tag_home'),
      icon: CupertinoIcons.house_fill,
      emptyText: _editing ? context.t('songlist_tag_home_empty') : null,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (_editing && customized)
          TagGroupAction(
            label: context.t('songlist_tag_home_reset'),
            onPress: () {
              setCustomTags(_source, null);
            },
          ),
        TagGroupAction(
          label: context.t(_editing ? 'songlist_tag_edit_done' : 'songlist_tag_edit'),
          bold: _editing,
          onPress: () => _setEditing(!_editing),
        ),
      ]),
      children: _editing
          ? [
              for (final t in home)
                TagChip(key: ValueKey('home|${t.id}'), label: t.name, mode: TagChipMode.remove, onPress: () => _toggleHome(t.id, t.name)),
            ]
          : [
              TagChip(
                key: const ValueKey('home|'),
                label: context.t('songlist_tag_default'),
                active: _activeId.isEmpty,
                onPress: () => widget.onTagChange(context.t('songlist_tag_default'), ''),
              ),
              for (final t in home)
                TagChip(
                  key: ValueKey('home|${t.id}'),
                  label: t.name,
                  active: _chipActive(t.id),
                  toggleable: _multiGroups != null,
                  onPress: () => _choose(t.name, t.id),
                ),
            ],
    );
  }

  Widget _group(_Group g, Set<String> homeIds) => TagGroup(
        key: ValueKey('${g.hot}|${g.name}'),
        name: g.name,
        icon: g.hot ? CupertinoIcons.flame_fill : null,
        children: [
          for (final item in g.list)
            Builder(builder: (context) {
              final id = item['id']?.toString() ?? '';
              final name = item['name']?.toString() ?? '';
              return TagChip(
                key: ValueKey(id),
                label: name,
                active: !_editing && _chipActive(id),
                toggleable: _multiGroups != null,
                mode: !_editing ? TagChipMode.select : (homeIds.contains(id) ? TagChipMode.added : TagChipMode.add),
                onPress: () => _editing ? _toggleHome(id, name) : _choose(name, id),
              );
            }),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final searching = _query.trim().isNotEmpty;
    // 没有自定义首页分类时，首页分类就是热门标签：浏览状态下不再重复显示「热门」组
    final dupHot = customTagsOf(_source) == null && !_editing && !searching;
    final groups = dupHot ? _visibleGroups.where((g) => !g.hot).toList() : _visibleGroups;
    Widget body;
    if (_groups.isEmpty && _loading) {
      body = const _Placeholder(child: IosLoadingView());
    } else if (_groups.isEmpty && _failed) {
      body = _Placeholder(child: IosEmptyState.error(inline: true, onRetry: () => _fetch(_source)));
    } else if (groups.isEmpty && searching) {
      body = _Placeholder(
        child: IosEmptyState(icon: CupertinoIcons.search, title: context.t('songlist_tag_empty'), inline: true),
      );
    } else {
      final homeIds = {for (final t in _homeTags) t.id};
      final showHome = !searching;
      body = ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.only(top: MuseloSpace.sm, bottom: MuseloSpace.md),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: groups.length + (showHome ? 1 : 0) + (_editing ? 1 : 0),
        itemBuilder: (context, i) {
          if (showHome && i == 0) return _homeGroup(context);
          if (showHome) i--;
          if (_editing) {
            if (i == 0) {
              return Padding(
                padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + MuseloSpace.xs, 0, IosMetrics.groupInset, MuseloSpace.md),
                child: MuseloText(context.t('songlist_tag_edit_tip'), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
              );
            }
            i--;
          }
          return _group(groups[i], homeIds);
        },
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, MuseloSpace.xs, IosMetrics.groupInset, MuseloSpace.xs),
        child: _SearchField(controller: _search, onChanged: (text) => setState(() => _query = text)),
      ),
      if (_multiGroups != null && !_editing)
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset + MuseloSpace.xs, MuseloSpace.xs, IosMetrics.groupInset, 0),
          child: MuseloText(context.t('songlist_tag_filter_tip'), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
        ),
      Flexible(child: body),
    ]);
  }
}

// 加载中 / 失败 / 无结果时的固定高度占位。
class _Placeholder extends StatelessWidget {
  final Widget child;
  const _Placeholder({required this.child});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: scaleSizeH(220),
        child: Center(child: Padding(padding: EdgeInsets.symmetric(horizontal: MuseloSpace.xl), child: child)),
      );
}

/// 分类搜索栏（共用的 [HomeSearchField]）；清除时清空文字并以空关键词过滤。
class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  const _SearchField({required this.controller, required this.onChanged});

  void _clear() {
    controller.clear();
    onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    return HomeSearchField(
      controller: controller,
      placeholder: context.t('songlist_tag_search'),
      returnKeyType: TextInputAction.search,
      onChangeText: onChanged,
      onClear: _clear,
    );
  }
}
