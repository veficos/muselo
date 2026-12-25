import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../components/common/button.dart';
import '../../../../components/common/drag_reorder.dart';
import '../../../../components/common/my_list_icon.dart';
import '../../../../core/list.dart' show moveUserList;
import '../../../../utils/list_manage.dart' show getListMusicSync;
import '../../../../components/common/song_artwork.dart';
import '../../../../components/common/text.dart';
import '../../../../components/glass/chrome_inset.dart';
import '../../../../components/glass/glass.dart';
import '../../../../components/ios/ios_list.dart' show IosSeparator;
import '../../../../components/ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../../../../core/common.dart' show updateSetting;
import '../../../../store/setting/hook.dart' show SettingValueBuilder;
import '../../../../components/ios/ios_tab_header.dart';
import '../../../../config/constant.dart';
import '../../../../core/local_music.dart' show LocalMusicLibrary;
import '../../../../core/list_cover.dart';
import '../../../../lang/i18n.dart';
import '../../../../models/types.dart';
import '../../../../navigation/navigation.dart' as navigations;
import '../../../../screens/downloads/index.dart' show DownloadsBadge;
import '../../../../screens/local_music/desktop.dart' show DesktopLocalTab, openDesktopLocalMusic;
import '../../../../store/common/state.dart';
import '../../../../store/list/hook.dart';
import '../../../../theme/theme.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../../utils/pixel_ratio.dart';

/// 手机收藏页列表布局的设置项 key：值为 `grid` 时是封面网格（默认），`list` 时一行一个。
const myListLayoutSetting = 'list.myListLayout';

/// 收藏页首屏：用与首页歌单相同的网格布局展示我的列表，手机可切换为列表布局，PC 固定为网格。
///
/// 系统列表固定在最前，手机上其后是「本地音乐」入口，再后是可拖拽排序的用户列表。
class MyListGrid extends StatefulWidget {
  final void Function(Map<String, dynamic> listInfo) onOpen;

  /// 弹出列表菜单：[anchor] 为触发控件的屏幕矩形；长按卡片时带 [preview]，以上下文菜单展示。
  final void Function(Map<String, dynamic> listInfo, int index, {Rect? anchor, Widget? preview}) onShowMenu;
  final VoidCallback onCreate;
  const MyListGrid({super.key, required this.onOpen, required this.onShowMenu, required this.onCreate});

  @override
  State<MyListGrid> createState() => _MyListGridState();
}

class _MyListGridState extends State<MyListGrid> {
  final _scroll = ScrollController();
  final _edge = ScrollEdgeController();

  // 用户列表可拖拽排序（触屏长按后拖动，PC 按住拖动）；「试听列表」「我的收藏」等系统列表固定在最前。
  final _reorder = DragReorderGroup(onReorder: (id, index) => moveUserList(id, index));

  // 按列表 id 固定的 GlobalKey：卡片位置变化（换行）时仍保住拖动中的控件和长按菜单的定位。
  final _itemKeys = <String, GlobalKey>{};
  final _coverKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    initListCovers();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _edge.dispose();
    _reorder.dispose();
    super.dispose();
  }

  // iOS 习惯：轻点导航标题回到顶部。
  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    _scroll.animateTo(0, duration: MuseloMotion.of(context, MuseloMotion.emphasized), curve: MuseloMotion.emphasizedCurve);
  }

  @override
  Widget build(BuildContext context) {
    // PC 的列表都在侧边栏里，收藏页固定为网格。
    if (isDesktopPlatform) return _build(context, false);
    return SettingValueBuilder<dynamic>(
      settingKey: myListLayoutSetting,
      builder: (context, layout) => _build(context, layout == 'list'),
    );
  }

  Widget _build(BuildContext context, bool asList) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScrollEdgeHeader(controller: _edge, child: IosTabHeader(
        title: context.t('nav_love'),
        semanticLabel: context.t('nav_love'),
        onTitlePress: _scrollToTop,
        indicator: const SizedBox.shrink(),
        actions: [
          IosHeaderAction(
            CupertinoIcons.arrow_up_arrow_down,
            context.t('transfers_title'),
            // PC 的下载与上传在「本地音乐」页的分页里管理，不另开传输页。
            () => isDesktopPlatform
                ? openDesktopLocalMusic(DesktopLocalTab.downloads)
                : navigations.pushDownloadsScreen(commonState.componentIds[ComponentIds.home]),
            badge: const DownloadsBadge(),
          ),
          if (!isDesktopPlatform)
            IosHeaderAction(
              asList ? CupertinoIcons.square_grid_2x2 : CupertinoIcons.list_bullet,
              context.t(asList ? 'mylist_layout_grid' : 'mylist_layout_list'),
              () => updateSetting({myListLayoutSetting: asList ? 'grid' : 'list'}),
            ),
          IosHeaderAction(CupertinoIcons.add, context.t('list_create'), widget.onCreate),
        ],
      )),
      Expanded(
        child: ScrollEdgeBody(controller: _edge, child: MyListsBuilder(
          builder: (context, allLists) => ListenableBuilder(listenable: _reorder, builder: (context, _) => LayoutBuilder(builder: (context, constraints) {
            final lists = _ordered(allLists);
            // 手机上「本地音乐」入口（以 null 表示）排在系统列表之后，不参与拖动排序；PC 的入口在侧边栏里。
            final entries = <Map<String, dynamic>?>[
              for (final l in lists) if (isSystemListId(l['id'])) l,
              if (!isDesktopPlatform) null,
              for (final l in lists) if (!isSystemListId(l['id'])) l,
            ];
            Widget entry(Map<String, dynamic>? info, double width, {required bool asList}) => info == null
                ? KeyedSubtree(key: const ValueKey('local_music'), child: LocalMusicEntry(width: width, asList: asList))
                : _item(info, allLists.indexOf(info), width, asList: asList);
            if (asList) {
              return ValueListenableBuilder<int>(
                valueListenable: listCoverRevision,
                builder: (context, _, _) => ListView.builder(
                  controller: _scroll,
                  padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context)),
                  itemCount: entries.length,
                  itemBuilder: (context, i) => entry(entries[i], constraints.maxWidth, asList: true),
                ),
              );
            }
            final minWidth = scaleSizeW(110);
            final gap = scaleSizeW(20);
            final width = constraints.maxWidth;
            final n = min(width / (minWidth + gap), 10.0);
            final computed = ((width - gap) / n).floorToDouble();
            final columns = max((width / computed).floor(), 2);
            final itemWidth = (width - gap) / columns;
            return ValueListenableBuilder<int>(
              valueListenable: listCoverRevision,
              builder: (context, _, _) => ListView.builder(
                controller: _scroll,
                padding: EdgeInsetsDirectional.only(start: gap / 2, end: gap / 2, bottom: ChromeInset.bottomOf(context)),
                itemCount: (entries.length / columns).ceil(),
                itemBuilder: (context, row) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var c = 0; c < columns; c++)
                    if (row * columns + c < entries.length)
                      entry(entries[row * columns + c], itemWidth, asList: false)
                    else
                      SizedBox(width: itemWidth),
                ]),
              ),
            );
          })),
        )),
      ),
    ]);
  }

  // 显示顺序：系统列表在前，用户列表按拖动中的预览顺序。
  List<Map<String, dynamic>> _ordered(List<Map<String, dynamic>> lists) {
    final system = [for (final l in lists) if (isSystemListId(l['id'])) l];
    final byId = {for (final l in lists) if (!isSystemListId(l['id'])) l['id'].toString(): l};
    return [...system, for (final id in _reorder.order(byId.keys.toList())) byId[id]!];
  }

  // 网格里的卡片或列表里的一行；[width] 为卡片宽度或整行宽度。
  Widget _item(Map<String, dynamic> info, int index, double width, {required bool asList}) {
    final id = info['id'].toString();
    final coverKey = _coverKeys.putIfAbsent(id, GlobalKey.new);
    void showMenu(Rect? anchor, Widget? preview) => widget.onShowMenu(info, index, anchor: anchor, preview: preview);
    Widget card({required bool longPressMenu, GlobalKey? coverKey, bool interactive = true}) => asList
        ? MyListRow(
            listInfo: info,
            coverKey: coverKey,
            longPressMenu: longPressMenu,
            onPress: interactive ? () => widget.onOpen(info) : () {},
            onMenu: interactive ? showMenu : (_, _) {},
          )
        : MyListCard(
            listInfo: info,
            width: width,
            coverKey: coverKey,
            longPressMenu: longPressMenu,
            onPress: interactive ? () => widget.onOpen(info) : () {},
            onMenu: interactive ? showMenu : (_, _) {},
          );
    if (isSystemListId(info['id'])) {
      return KeyedSubtree(key: ValueKey(id), child: card(longPressMenu: true, coverKey: coverKey));
    }
    return DragReorderItem(
      // 网格与列表各用一组 key，切换布局时不会把同一个 GlobalKey 挂到两种控件上。
      key: _itemKeys.putIfAbsent('${asList ? 'l' : 'g'}:$id', GlobalKey.new),
      group: _reorder,
      id: id,
      axis: asList ? Axis.vertical : null,
      feedback: SizedBox(width: width, child: card(longPressMenu: false, interactive: false)),
      // 触屏上长按后没拖动就松手时，弹出原来的长按菜单（带封面预览）。
      onLongPress: () {
        final ctx = coverKey.currentContext;
        final rect = ctx == null ? null : iosMenuAnchorOf(ctx);
        if (rect == null) return;
        showMenu(rect, MyListCover(listId: info['id'], musics: getListMusicSync(info['id']), size: rect.width));
      },
      child: card(longPressMenu: false, coverKey: coverKey),
    );
  }
}

/// 手机收藏页里的「本地音乐」入口：样式与列表卡片/列表行一致，封面是文件夹图标，点击打开本地音乐页。
///
/// 以前要经「设置 › 本地音乐 › 全部歌曲」进入。歌曲数在本地音乐加载过之后才显示，这里不主动扫描、不申请权限。
class LocalMusicEntry extends StatelessWidget {
  final double width;
  final bool asList;
  const LocalMusicEntry({super.key, required this.width, required this.asList});

  void _open() => navigations.pushLocalMusicScreen(commonState.componentIds[ComponentIds.home]);

  Widget _cover(BuildContext context, double size) {
    final tokens = context.theme.tokens;
    return Container(
      width: size,
      height: size,
      color: tokens.accent.withValues(alpha: 0.14),
      alignment: Alignment.center,
      child: Icon(CupertinoIcons.folder_fill, size: size * 0.42, color: tokens.accent),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final library = LocalMusicLibrary.instance;
    final name = context.t('local_music_nav');
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final count = library.loaded ? context.t('mylist_song_count', {'count': library.songCount}) : '';
        if (asList) {
          final coverSize = scaleSizeW(56);
          final gutter = MuseloSpace.gutter;
          return Semantics(
            button: true,
            label: name,
            child: MuseloTouchableOpacity(
              activeOpacity: 0.7,
              onPress: _open,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: EdgeInsetsDirectional.only(start: gutter, end: gutter, top: scaleSizeH(8), bottom: scaleSizeH(8)),
                  child: Row(children: [
                    ClipRSuperellipse(borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(8))), child: _cover(context, coverSize)),
                    SizedBox(width: MuseloSpace.md),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        MuseloText(name, size: MuseloType.ptBody, color: theme.tokens.label, numberOfLines: 1),
                        if (count.isNotEmpty) ...[
                          SizedBox(height: scaleSizeH(2)),
                          MuseloText(count, size: MuseloType.ptSubhead, color: theme.tokens.labelSecondary, numberOfLines: 1),
                        ],
                      ]),
                    ),
                    Icon(CupertinoIcons.chevron_right, size: scaleSizeW(14), color: theme.tokens.labelTertiary),
                  ]),
                ),
                IosSeparator(indent: gutter + coverSize + MuseloSpace.md),
              ]),
            ),
          );
        }
        final coverSize = width - scaleSizeW(15);
        final radius = BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10)));
        return SizedBox(
          width: width,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: scaleSizeW(7.5), vertical: scaleSizeH(10)),
            child: Semantics(
              button: true,
              label: name,
              child: MuseloTouchableOpacity(
                activeOpacity: 0.7,
                onPress: _open,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  ClipRSuperellipse(borderRadius: radius, child: _cover(context, coverSize)),
                  SizedBox(height: MuseloSpace.sm),
                  MuseloText(name, size: MuseloType.ptLabel, color: theme.tokens.label, numberOfLines: 2),
                  SizedBox(height: scaleSizeH(2)),
                  MuseloText(count, size: MuseloType.ptCaption2, color: theme.tokens.labelSecondary, numberOfLines: 1),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 列表布局的一行：小封面、列表名和歌曲数，右侧「⋯」。
class MyListRow extends StatelessWidget {
  final Map<String, dynamic> listInfo;
  final VoidCallback onPress;

  /// 弹出菜单：轻点「⋯」时传（按钮矩形, null），长按时传（封面矩形, 封面预览）。
  final void Function(Rect? anchor, Widget? preview) onMenu;
  final GlobalKey? coverKey;
  final bool longPressMenu;
  const MyListRow({
    super.key,
    required this.listInfo,
    required this.onPress,
    required this.onMenu,
    this.coverKey,
    this.longPressMenu = true,
  });

  @override
  Widget build(BuildContext context) {
    final coverKey = this.coverKey ?? GlobalKey();
    final theme = context.theme;
    final name = myListName(context, listInfo);
    final coverSize = scaleSizeW(56);
    final gutter = MuseloSpace.gutter;
    final radius = BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(8)));
    return ListMusicsBuilder(
      listId: listInfo['id'],
      builder: (context, musics) => Semantics(
        button: true,
        label: name,
        child: MuseloTouchableOpacity(
          activeOpacity: 0.7,
          onPress: onPress,
          onLongPress: !longPressMenu ? null : () {
            final ctx = coverKey.currentContext;
            final rect = ctx == null ? null : iosMenuAnchorOf(ctx);
            if (rect == null) return;
            onMenu(rect, MyListCover(listId: listInfo['id'], musics: musics, size: rect.width));
          },
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsetsDirectional.only(start: gutter, top: scaleSizeH(8), bottom: scaleSizeH(8)),
              child: Row(children: [
                ClipRSuperellipse(
                  key: coverKey,
                  borderRadius: radius,
                  child: MyListCover(listId: listInfo['id'], musics: musics, size: coverSize),
                ),
                SizedBox(width: MuseloSpace.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    MuseloText(name, size: MuseloType.ptBody, color: theme.tokens.label, numberOfLines: 1),
                    SizedBox(height: scaleSizeH(2)),
                    MuseloText(
                      context.t('mylist_song_count', {'count': musics.length}),
                      size: MuseloType.ptSubhead,
                      color: theme.tokens.labelSecondary,
                      numberOfLines: 1,
                    ),
                  ]),
                ),
                Builder(builder: (context) => Semantics(
                  button: true,
                  label: '${context.t('list_more')} $name',
                  excludeSemantics: true,
                  child: MuseloTouchableOpacity(
                    activeOpacity: 0.5,
                    onPress: () => onMenu(iosMenuAnchorOf(context), null),
                    child: SizedBox(
                      width: MuseloSize.touchTarget + gutter / 2,
                      height: MuseloSize.touchTarget,
                      child: Center(child: Icon(CupertinoIcons.ellipsis, size: scaleSizeW(18), color: theme.tokens.labelSecondary)),
                    ),
                  ),
                )),
              ]),
            ),
            IosSeparator(indent: gutter + coverSize + MuseloSpace.md),
          ]),
        ),
      ),
    );
  }
}

/// 网格布局的列表卡片：封面、列表名、歌曲数和「⋯」。PC 上右键在指针处弹出同一个菜单。
class MyListCard extends StatelessWidget {
  final Map<String, dynamic> listInfo;
  final double width;
  final VoidCallback onPress;

  /// 弹出菜单：轻点「⋯」时传（按钮矩形, null），长按卡片时传（封面矩形, 封面预览）。
  final void Function(Rect? anchor, Widget? preview) onMenu;

  /// 封面的 key，长按菜单从这里定位；不传时自己建一个。
  final GlobalKey? coverKey;

  /// 是否由卡片自己处理长按弹菜单。可拖拽排序的卡片由 [DragReorderItem] 处理长按，需关掉。
  final bool longPressMenu;
  const MyListCard({
    super.key,
    required this.listInfo,
    required this.width,
    required this.onPress,
    required this.onMenu,
    this.coverKey,
    this.longPressMenu = true,
  });

  @override
  Widget build(BuildContext context) {
    final coverKey = this.coverKey ?? GlobalKey();
    final theme = context.theme;
    final coverSize = width - scaleSizeW(15);
    final name = myListName(context, listInfo);
    final radius = BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10)));
    return SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scaleSizeW(7.5), vertical: scaleSizeH(10)),
        child: ListMusicsBuilder(
          listId: listInfo['id'],
          builder: (context, musics) => Semantics(
            button: true,
            label: name,
            child: MuseloTouchableOpacity(
              activeOpacity: 0.7,
              onPress: onPress,
              onLongPress: !longPressMenu ? null : () {
                final ctx = coverKey.currentContext;
                final rect = ctx == null ? null : iosMenuAnchorOf(ctx);
                if (rect == null) return;
                onMenu(rect, MyListCover(listId: listInfo['id'], musics: musics, size: rect.width));
              },
              // PC 上右键在指针处弹出同一个列表菜单（导入、导出、删除等）。
              child: GestureDetector(
                onSecondaryTapUp: isDesktopPlatform ? (d) => onMenu(d.globalPosition & Size.zero, null) : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                DecoratedBox(
                  key: coverKey,
                  decoration: ShapeDecoration(
                    shape: RoundedSuperellipseBorder(borderRadius: radius),
                    shadows: [BoxShadow(color: theme.tokens.artworkShadow.withValues(alpha: 0.08), blurRadius: scaleSizeW(8), offset: Offset(0, scaleSizeH(2)))],
                  ),
                  child: ClipRSuperellipse(
                    borderRadius: radius,
                    child: MyListCover(listId: listInfo['id'], musics: musics, size: coverSize),
                  ),
                ),
                SizedBox(height: MuseloSpace.sm),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      MuseloText(name, size: MuseloType.ptLabel, color: theme.tokens.label, numberOfLines: 2),
                      SizedBox(height: scaleSizeH(2)),
                      MuseloText(
                        context.t('mylist_song_count', {'count': musics.length}),
                        size: MuseloType.ptCaption2,
                        color: theme.tokens.labelSecondary,
                        numberOfLines: 1,
                      ),
                    ]),
                  ),
                  // 图标只有 18pt，点按区域做成 40×44pt（超过 28pt 最小值，接近 44pt 默认值）。
                  // 不能用 OverflowBox 往外溢出来扩大点按区域：Flutter 的点按检测不会越过父级边界。
                  Builder(builder: (context) => Semantics(
                    button: true,
                    label: '${context.t('list_more')} $name',
                    excludeSemantics: true,
                    child: MuseloTouchableOpacity(
                      activeOpacity: 0.5,
                      onPress: () => onMenu(iosMenuAnchorOf(context), null),
                      child: SizedBox(
                        width: scaleSizeW(40),
                        height: MuseloSize.touchTarget,
                        child: Align(
                          alignment: AlignmentDirectional.topEnd,
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(top: scaleSizeH(1)),
                            child: Icon(CupertinoIcons.ellipsis, size: scaleSizeW(18), color: theme.tokens.labelSecondary),
                          ),
                        ),
                      ),
                    ),
                  )),
                ]),
              ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 列表封面：优先用用户自定义的图片；否则用前四首歌的封面拼成 2×2，不足四首时用第一首，空列表显示列表图标。
class MyListCover extends StatelessWidget {
  final dynamic listId;
  final List<MusicInfo> musics;
  final double size;
  const MyListCover({super.key, required this.listId, required this.musics, required this.size});

  @override
  Widget build(BuildContext context) {
    final custom = listCoverPath(listId);
    if (custom != null) {
      final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
      return Image(
        image: ResizeImage(FileImage(File(custom)), width: px, height: px, policy: ResizeImagePolicy.fit),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, error, stack) => _fallback(context),
      );
    }
    return _fallback(context);
  }

  Widget _fallback(BuildContext context) {
    if (musics.isEmpty) {
      final (icon, color) = myListIcon(context, listId);
      return Container(
        width: size,
        height: size,
        color: color,
        child: Icon(icon, size: size * 0.4, color: context.theme.tokens.onArtwork),
      );
    }
    if (musics.length < 4) return SongArtwork(musicInfo: musics.first, dimension: size, rounded: false);
    final half = size / 2;
    return SizedBox.square(
      dimension: size,
      child: Column(children: [
        for (var r = 0; r < 2; r++)
          Row(children: [
            for (var c = 0; c < 2; c++) SongArtwork(musicInfo: musics[r * 2 + c], dimension: half, rounded: false),
          ]),
      ]),
    );
  }
}
