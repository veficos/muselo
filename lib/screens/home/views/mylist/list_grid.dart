import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../components/common/button.dart';
import '../../../../components/common/drag_reorder.dart';
import '../../../../components/common/my_list_icon.dart';
import '../../../../core/my_list_layout.dart';
import '../../../../store/list/state.dart' show listState;
import '../../../../utils/list_manage.dart' show getListMusicSync;
import '../../../../components/common/song_artwork.dart';
import '../../../../components/common/text.dart';
import '../../../../components/glass/chrome_inset.dart';
import '../../../../components/glass/glass.dart';
import '../../../../components/ios/ios_list.dart' show IosSeparator;
import '../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../core/common.dart' show updateSetting;
import '../../../../store/setting/hook.dart' show SettingValueBuilder;
import '../../../../components/ios/ios_tab_header.dart';
import '../../../../config/constant.dart';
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
/// 全部列表（含「播放列表」「我的收藏」）都可拖动排序，两个系统列表还可以从菜单隐藏，
/// 隐藏后在列表末尾出现「显示已隐藏的列表」。顶栏右侧是本地音乐、下载 / 上传等入口。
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

  // 全部列表都可拖动排序（触屏长按后拖动，PC 按住拖动），顺序规则见 core/my_list_layout.dart。
  final _reorder = DragReorderGroup(onReorder: (id, index) => unawaited(reorderMyList(listState.allList, id, index)));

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

  // 顶栏右侧的入口。PC：本地音乐、下载、上传各一个按钮（都打开本地音乐页的对应分页，侧边栏不再单独放本地音乐）；
  // 手机：本地音乐、传输（下载与上传）、布局切换。
  List<IosHeaderAction> _actions(BuildContext context, bool asList) => [
        if (isDesktopPlatform) ...[
          IosHeaderAction(CupertinoIcons.music_albums, context.t('local_music_nav'), () => unawaited(openDesktopLocalMusic(DesktopLocalTab.songs))),
          IosHeaderAction(
            CupertinoIcons.arrow_down_circle,
            context.t('downloads_title'),
            () => unawaited(openDesktopLocalMusic(DesktopLocalTab.downloads)),
            badge: const DownloadsBadge(),
          ),
          IosHeaderAction(CupertinoIcons.arrow_up_circle, context.t('uploads_tab'), () => unawaited(openDesktopLocalMusic(DesktopLocalTab.uploads))),
        ] else ...[
          IosHeaderAction(
            CupertinoIcons.music_albums,
            context.t('local_music_nav'),
            () => navigations.pushLocalMusicScreen(commonState.componentIds[ComponentIds.home]),
          ),
          IosHeaderAction(
            CupertinoIcons.arrow_up_arrow_down,
            context.t('transfers_title'),
            () => navigations.pushDownloadsScreen(commonState.componentIds[ComponentIds.home]),
            badge: const DownloadsBadge(),
          ),
          IosHeaderAction(
              asList ? CupertinoIcons.square_grid_2x2 : CupertinoIcons.list_bullet,
              context.t(asList ? 'mylist_layout_grid' : 'mylist_layout_list'),
            () => updateSetting({myListLayoutSetting: asList ? 'grid' : 'list'}),
          ),
        ],
        IosHeaderAction(CupertinoIcons.add, context.t('list_create'), widget.onCreate),
      ];

  // 有隐藏的系统列表时排在最后的一行：点按弹出菜单，逐个恢复显示。
  Widget _hiddenFooter(BuildContext context, List<Map<String, dynamic>> allLists, List<String> hidden) {
    final tokens = context.theme.tokens;
    final label = context.t('mylist_show_hidden', {'count': '${hidden.length}'});
    // 只让文字这一小块可点，菜单从它下方弹出（整行可点时菜单会贴到行的最右端）。
    return Center(child: Builder(builder: (context) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.6,
        onPress: () async {
          final id = await showIosPullDownMenu<String>(
            context: context,
            anchor: iosMenuAnchorOf(context),
            sections: [
              IosMenuSection([
                for (final l in allLists)
                  if (hidden.contains(l['id']))
                    IosMenuItem(l['id'].toString(), context.t('mylist_unhide', {'name': myListName(context, l)}), icon: CupertinoIcons.eye),
              ]),
            ],
          );
          if (id != null) setSystemListHidden(id, false);
        },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: scaleSizeH(16), horizontal: MuseloSpace.md),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(CupertinoIcons.eye_slash, size: scaleSizeW(15), color: tokens.labelSecondary),
            SizedBox(width: MuseloSpace.xs),
            MuseloText(label, size: MuseloType.ptSubhead, color: tokens.labelSecondary, numberOfLines: 1),
          ]),
        ),
      ),
    )));
  }

  Widget _build(BuildContext context, bool asList) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScrollEdgeHeader(controller: _edge, child: IosTabHeader(
        title: context.t('nav_love'),
        semanticLabel: context.t('nav_love'),
        onTitlePress: _scrollToTop,
        indicator: const SizedBox.shrink(),
        actions: _actions(context, asList),
      )),
      Expanded(
        child: ScrollEdgeBody(controller: _edge, child: MyListsBuilder(
          builder: (context, allLists) => MyListLayoutBuilder(builder: (context, hidden, positions) => ListenableBuilder(listenable: _reorder, builder: (context, _) => LayoutBuilder(builder: (context, constraints) {
            final visible = visibleMyLists(allLists, hidden: hidden.join(','), positions: positions);
            final byId = {for (final l in visible) l['id'].toString(): l};
            final entries = [for (final id in _reorder.order(byId.keys.toList())) byId[id]!];
            Widget entry(Map<String, dynamic> info, double width, {required bool asList}) => _item(info, allLists.indexOf(info), width, asList: asList);
            final footer = hidden.isEmpty ? null : _hiddenFooter(context, allLists, hidden);
            if (asList) {
              return ValueListenableBuilder<int>(
                valueListenable: listCoverRevision,
                builder: (context, _, _) => ListView.builder(
                  controller: _scroll,
                  padding: EdgeInsets.only(bottom: ChromeInset.bottomOf(context)),
                  itemCount: entries.length + (footer == null ? 0 : 1),
                  itemBuilder: (context, i) => i < entries.length ? entry(entries[i], constraints.maxWidth, asList: true) : footer!,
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
                itemCount: (entries.length / columns).ceil() + (footer == null ? 0 : 1),
                itemBuilder: (context, row) => row * columns >= entries.length
                    ? footer!
                    : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (var c = 0; c < columns; c++)
                          if (row * columns + c < entries.length)
                            entry(entries[row * columns + c], itemWidth, asList: false)
                          else
                            SizedBox(width: itemWidth),
                      ]),
              ),
            );
          }))),
        )),
      ),
    ]);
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
