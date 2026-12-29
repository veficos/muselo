import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;

import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../components/ios/ios_tab_header.dart';
import '../../../../../core/common.dart' show setNavActiveId;
import '../../../../../event/app_event.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/songlist/state.dart';

import '../../../../../components/ios/ios_theme.dart';
import 'open_list/index.dart';
import 'source_selector.dart';
import 'tag/index.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 首页歌单的顶栏：平台选择、搜索与「⋯」菜单、分类行。
class HeaderBar extends StatefulWidget {
  final void Function(String id) onSortChange;
  final void Function(String name, String id) onTagChange;
  final void Function(String source) onSourceChange;
  const HeaderBar({super.key, required this.onSortChange, required this.onTagChange, required this.onSourceChange});
  @override
  State<HeaderBar> createState() => HeaderBarState();
}

/// 「更多」菜单中排序以外的两项；以 \u0000 开头，避免与排序 id 冲突。
const _openListAction = '\u0000open';
const _editTagsAction = '\u0000edit_tags';

class HeaderBarState extends State<HeaderBar> {
  final _tagKey = GlobalKey<TagState>();
  final _openListKey = GlobalKey<OpenListState>();
  final _sourceSelectorKey = GlobalKey<SonglistSourceSelectorState>();
  final _buttonsKey = GlobalKey();

  String _source = '';
  String _sortId = '';

  /// 同步当前平台、排序与分类到顶栏各部件。
  void setSource(String source, String sortId, String tagName, String tagId) {
    if (mounted) {
      setState(() {
        _source = source;
        _sortId = sortId;
      });
    }
    _tagKey.currentState?.setSelectedTagInfo(source, tagName, tagId);
    _sourceSelectorKey.currentState?.setSource(source);
    _openListKey.currentState?.setInfo(source);
  }

  /// 排序项文案：常见排序（hot、new…）用本地化的 songlist_<tid>；平台源脚本自定义的排序（例如哔哩哔哩的
  /// click、pubdate）没有对应词条，显示脚本给的 name（再没有就显示 id）。
  static String _sortLabel(BuildContext context, Map<String, dynamic> sort) {
    final label = context.t('songlist_${sort['tid']}');
    if (label.isNotEmpty) return label;
    final name = sort['name']?.toString() ?? '';
    return name.isNotEmpty ? name : '${sort['id']}';
  }

  /// 「⋯」下拉菜单：第一组是排序（当前排序打勾，只有一种排序的平台不显示），
  /// 第二组是打开歌单链接与编辑首页分类。
  Future<void> _showMore() async {
    final sortList = songlistState.sortList[_source] ?? const <Map<String, dynamic>>[];
    final anchor = _buttonsKey.currentContext;
    if (anchor == null) return;
    final id = await showIosPullDownMenu<String>(
      context: anchor,
      sections: [
        if (sortList.length >= 2)
          IosMenuSection(title: context.t('songlist_sort_menu'), [
            for (final s in sortList)
              IosMenuItem(s['id'].toString(), _sortLabel(context, s), checked: s['id'].toString() == _sortId),
          ]),
        IosMenuSection([
          IosMenuItem(_openListAction, context.t('songlist_open'), icon: CupertinoIcons.link),
          IosMenuItem(_editTagsAction, context.t('songlist_tag_edit_home'), icon: CupertinoIcons.square_list),
        ]),
      ],
    );
    if (!mounted || id == null) return;
    switch (id) {
      case _openListAction:
        _openListKey.currentState?.open();
      case _editTagsAction:
        appEvent.showSonglistTagList(_source, _tagKey.currentState?.activeId ?? '', true);
      default:
        if (id == _sortId) return;
        setState(() => _sortId = id);
        widget.onSortChange(id);
    }
  }

  /// iOS 大标题式顶栏：平台名作标题（轻点展开平台菜单），右侧是搜索与「⋯」（排序、打开歌单、编辑分类）；
  /// 下面只留一行分类。
  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: IosTabHeader.height,
        child: Padding(
          padding: isDesktopPlatform
              ? const EdgeInsetsDirectional.only(start: 20, end: 16)
              : EdgeInsetsDirectional.only(start: IosMetrics.groupInset, end: MuseloSpace.sm),
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SonglistSourceSelector(key: _sourceSelectorKey, onSourceChange: widget.onSourceChange),
              ),
            ),
            OpenList(key: _openListKey),
            KeyedSubtree(
              key: _buttonsKey,
              child: IosHeaderButtons(actions: [
                // 手机：搜索入口在首页右上角（底部标签栏只有四个标签）。桌面标题栏一直有全局搜索框，不再重复
                if (!isDesktopPlatform) IosHeaderAction(CupertinoIcons.search, context.t('nav_search'), () => setNavActiveId('nav_search')),
                IosHeaderAction(CupertinoIcons.ellipsis, context.t('list_more'), _showMore),
              ]),
            ),
          ]),
        ),
      ),
      // 分类行自带 44pt 的点按高度（胶囊上下各 6pt 空白），不再另加底部间距
      Tag(key: _tagKey, onTagChange: widget.onTagChange),
    ]);
  }
}
