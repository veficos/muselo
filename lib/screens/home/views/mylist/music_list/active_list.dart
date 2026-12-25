import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';
import '../index.dart' show myListOpenedId;
import '../list_grid.dart' show MyListCover;
import '../../../../../components/common/text.dart';
import '../../../../../core/player/play_queue.dart';
import '../../../../../desktop/shell/controls.dart';
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;

import '../../../../../components/common/my_list_icon.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../components/ios/ios_tab_header.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/list.dart';
import '../../../../../event/app_event.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/list/hook.dart';
import '../../../../../store/list/state.dart';
import '../../../../../store/setting/hook.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/data.dart';
import '../../../../../utils/legacy_string.dart';
import '../../../../../utils/pixel_ratio.dart';

/// 桌面歌单头部的封面边长。
const double desktopListCoverSize = 148;

/// 桌面歌单头部的总高度：上边距 20、封面、下边距 16。
const double desktopActiveListHeight = 20 + desktopListCoverSize + 16;

/// 桌面头部中按钮行在头部内的位置；多选栏、列表内搜索栏盖在这一行上。
const EdgeInsets desktopActiveListToolbarInsets = EdgeInsets.fromLTRB(20 + desktopListCoverSize + 20, 0, 20, 16);

/// 桌面头部按钮行的高度。
const double desktopActiveListToolbarHeight = 32;

/// 收藏页歌曲列表的头部：显示当前列表名，提供列表内搜索和「⋯」菜单。
///
/// 手机上是大标题栏（轻点标题打开列表切换面板，长按滚回顶部）；桌面上是带大封面的歌单头部。
/// 首次创建时恢复上次打开的列表。
class ActiveList extends StatefulWidget {
  final VoidCallback onShowSearchBar;
  final VoidCallback onScrollToTop;
  final VoidCallback? onBack;

  /// 点「⋯」时调用，参数是按钮所在位置的屏幕矩形，菜单从它下方展开。
  final void Function(Rect? anchor) onShowMenu;
  const ActiveList({super.key, required this.onShowSearchBar, required this.onScrollToTop, required this.onShowMenu, this.onBack});
  @override
  State<ActiveList> createState() => ActiveListState();
}

/// [ActiveList] 的状态。
class ActiveListState extends State<ActiveList> {
  final _buttonsKey = GlobalKey();
  bool _visibleBar = true;

  /// 显示或隐藏头部操作（多选栏、搜索栏打开时隐藏）；隐藏时淡出且不响应点击。
  void setVisibleBar(bool visible) => setState(() => _visibleBar = visible);

  // 顶栏尾部「⋯」所在处的矩形，菜单与它的尾边对齐、在顶栏下方展开。
  Rect? _menuAnchor() {
    final ctx = _buttonsKey.currentContext;
    final r = ctx == null ? null : iosMenuAnchorOf(ctx);
    if (r == null) return null;
    return Rect.fromLTRB(r.right - IosMetrics.touchTarget - MuseloSpace.sm, r.top, r.right - MuseloSpace.sm, r.bottom);
  }

  @override
  void initState() {
    super.initState();
    // 恢复上次打开的列表。若此时桌面侧边栏已要求打开某个列表，以那个为准，否则晚到的异步读取会把它覆盖掉。
    getListPrevSelectId().then((id) {
      if (myListOpenedId.value == null) setActiveList(id);
    });
  }

  // 桌面端的歌单头部（网易云音乐/Apple Music 风格）：左边大封面（双击播放），右边「列表」标签、列表名、歌曲数，
  // 底部一行操作（播放全部、在列表中搜索、⋯）。多选栏和搜索栏打开时只盖住这一行，封面与标题保留。
  Widget _buildDesktop(BuildContext context, dynamic id, String name) {
    final tokens = context.theme.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: ListMusicsBuilder(
        listId: id,
        builder: (context, musics) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            onDoubleTap: musics.isEmpty ? null : () => playMyList(id, 0),
            child: Container(
              width: desktopListCoverSize,
              height: desktopListCoverSize,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                boxShadow: [BoxShadow(color: tokens.artworkShadow, blurRadius: 18, offset: const Offset(0, 6))],
              ),
              child: MyListCover(listId: id, musics: musics, size: desktopListCoverSize),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 4),
              Row(children: [
                MyListIconTile(id: id, size: 18),
                const SizedBox(width: 6),
                MuseloText(context.t('desktop_list_label'), size: 12, fontWeight: MuseloType.semibold, color: tokens.labelSecondary),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    child: MuseloText(name, size: MuseloType.ptDisplay, fontWeight: MuseloType.bold, color: tokens.label, numberOfLines: 1),
                  ),
                ),
                ListFetchingBuilder(
                  listId: id,
                  builder: (context, fetching) => fetching
                      ? Padding(padding: const EdgeInsets.only(left: 10), child: CupertinoActivityIndicator(radius: 7, color: tokens.labelSecondary))
                      : const SizedBox.shrink(),
                ),
              ]),
              const SizedBox(height: 4),
              MuseloText(context.t('player_queue_count', {'num': musics.length}), size: 13, color: tokens.labelSecondary),
              const Spacer(),
              IgnorePointer(
                ignoring: !_visibleBar,
                child: AnimatedOpacity(
                  opacity: _visibleBar ? 1 : 0,
                  duration: MuseloMotion.of(context, MuseloMotion.fast),
                  child: SizedBox(
                    height: desktopActiveListToolbarHeight,
                    child: Row(children: [
                      DesktopButton(
                        label: context.t('play_all'),
                        icon: CupertinoIcons.play_fill,
                        primary: true,
                        onTap: musics.isEmpty ? null : () => playMyList(id, 0),
                      ),
                      const SizedBox(width: 10),
                      DesktopButton(label: context.t('list_search_placeholder'), icon: CupertinoIcons.search, onTap: widget.onShowSearchBar),
                      const SizedBox(width: 6),
                      KeyedSubtree(
                        key: _buttonsKey,
                        child: DesktopIconButton(
                          label: context.t('list_more'),
                          onTap: () {
                            if (listState.activeListId == null) return;
                            final ctx = _buttonsKey.currentContext;
                            widget.onShowMenu(ctx == null ? null : iosMenuAnchorOf(ctx));
                          },
                          child: Icon(CupertinoIcons.ellipsis, size: 17, color: tokens.labelSecondary),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    if (isDesktopPlatform) {
      return SettingValueBuilder<dynamic>(
        settingKey: 'common.langId',
        builder: (context, _) => ActiveListIdBuilder(
          builder: (context, id) => MyListsBuilder(
            builder: (context, allList) {
              final info = allList.where((l) => legacyJsonEqual(l['id'], id)).firstOrNull ?? <String, dynamic>{'id': id, 'name': ''};
              return _buildDesktop(context, id, myListName(context, info));
            },
          ),
        ),
      );
    }
    return IgnorePointer(
      ignoring: !_visibleBar,
      child: AnimatedOpacity(
        opacity: _visibleBar ? 1 : 0,
        duration: MuseloMotion.of(context, MuseloMotion.fast),
        child: SettingValueBuilder<dynamic>(
          settingKey: 'common.langId',
          builder: (context, _) => ActiveListIdBuilder(
            builder: (context, id) => MyListsBuilder(
              builder: (context, allList) {
                final info = allList.where((l) => legacyJsonEqual(l['id'], id)).firstOrNull ?? <String, dynamic>{'id': id, 'name': ''};
                final name = myListName(context, info);
                return KeyedSubtree(key: _buttonsKey, child: IosTabHeader(
                  title: name,
                  semanticLabel: '${context.t('mylist_title')}: $name',
                  onTitlePress: () => appEvent.changeLoveListVisible(true),
                  onTitleLongPress: widget.onScrollToTop,
                  onBack: widget.onBack,
                  backLabel: context.t('nav_love'),
                  tile: MyListIconTile(id: id, size: 32),
                  indicator: ListFetchingBuilder(
                    listId: id,
                    builder: (context, fetching) => fetching
                        ? CupertinoActivityIndicator(radius: scaleSizeW(7), color: IosColors.secondaryLabel(theme))
                        // 与首页平台标题、IosTabHeader 的默认箭头一致：13pt、标签色。
                        : Icon(CupertinoIcons.chevron_down, size: scaleSizeW(13), color: theme.tokens.label),
                  ),
                  actions: [
                    IosHeaderAction(CupertinoIcons.search, context.t('list_search_placeholder'), widget.onShowSearchBar),
                    IosHeaderAction(CupertinoIcons.ellipsis, context.t('list_more'), () {
                      if (listState.activeListId != null) widget.onShowMenu(_menuAnchor());
                    }),
                  ],
                ));
              },
            ),
          ),
        ),
      ),
    );
  }
}
