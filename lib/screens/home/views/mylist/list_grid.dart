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
import '../../../../components/ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../../../../components/ios/ios_tab_header.dart';
import '../../../../config/constant.dart';
import '../../../../core/list_cover.dart';
import '../../../../lang/i18n.dart';
import '../../../../models/types.dart';
import '../../../../navigation/navigation.dart' as navigations;
import '../../../../screens/downloads/index.dart' show DownloadsBadge;
import '../../../../store/common/state.dart';
import '../../../../store/list/hook.dart';
import '../../../../theme/theme.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../../utils/pixel_ratio.dart';

/// 收藏页首屏：与首页歌单相同的网格布局展示我的列表。
class MyListGrid extends StatefulWidget {
  final void Function(Map<String, dynamic> listInfo) onOpen;
  /// 列表菜单：[anchor] 为触发控件的屏幕矩形；长按卡片时带 [preview]（上下文菜单）。
  final void Function(Map<String, dynamic> listInfo, int index, {Rect? anchor, Widget? preview}) onShowMenu;
  final VoidCallback onCreate;
  const MyListGrid({super.key, required this.onOpen, required this.onShowMenu, required this.onCreate});

  @override
  State<MyListGrid> createState() => _MyListGridState();
}

class _MyListGridState extends State<MyListGrid> {
  final _scroll = ScrollController();
  final _edge = ScrollEdgeController();

  /// 用户列表可拖拽排序（触屏长按拖动，PC 按住拖动）；「试听列表」「我的收藏」固定在最前。
  final _reorder = DragReorderGroup(onReorder: (id, index) => moveUserList(id, index));
  /// 卡片位置变了（换行）也保住拖动中的控件与长按菜单的定位。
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

  /// iOS：轻点导航标题回到顶部。
  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    _scroll.animateTo(0, duration: MuseloMotion.of(context, MuseloMotion.emphasized), curve: MuseloMotion.emphasizedCurve);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScrollEdgeHeader(controller: _edge, child: IosTabHeader(
        title: context.t('nav_love'),
        semanticLabel: context.t('nav_love'),
        onTitlePress: _scrollToTop,
        indicator: const SizedBox.shrink(),
        actions: [
          IosHeaderAction(
            CupertinoIcons.arrow_down,
            context.t('downloads_title'),
            () => navigations.pushDownloadsScreen(commonState.componentIds[ComponentIds.home]),
            badge: const DownloadsBadge(),
          ),
          IosHeaderAction(CupertinoIcons.add, context.t('list_create'), widget.onCreate),
        ],
      )),
      Expanded(
        child: ScrollEdgeBody(controller: _edge, child: MyListsBuilder(
          builder: (context, allLists) => ListenableBuilder(listenable: _reorder, builder: (context, _) => LayoutBuilder(builder: (context, constraints) {
            final lists = _ordered(allLists);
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
                itemCount: (lists.length / columns).ceil(),
                itemBuilder: (context, row) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var c = 0; c < columns; c++)
                    if (row * columns + c < lists.length)
                      _card(lists[row * columns + c], allLists.indexOf(lists[row * columns + c]), itemWidth)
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

  /// 显示顺序：系统列表在前，用户列表按拖动中的预览顺序。
  List<Map<String, dynamic>> _ordered(List<Map<String, dynamic>> lists) {
    final system = [for (final l in lists) if (isSystemListId(l['id'])) l];
    final byId = {for (final l in lists) if (!isSystemListId(l['id'])) l['id'].toString(): l};
    return [...system, for (final id in _reorder.order(byId.keys.toList())) byId[id]!];
  }

  Widget _card(Map<String, dynamic> info, int index, double width) {
    final id = info['id'].toString();
    final coverKey = _coverKeys.putIfAbsent(id, GlobalKey.new);
    void showMenu(Rect? anchor, Widget? preview) => widget.onShowMenu(info, index, anchor: anchor, preview: preview);
    Widget card({required bool longPressMenu}) => MyListCard(
          listInfo: info,
          width: width,
          coverKey: coverKey,
          longPressMenu: longPressMenu,
          onPress: () => widget.onOpen(info),
          onMenu: showMenu,
        );
    if (isSystemListId(info['id'])) return KeyedSubtree(key: ValueKey(id), child: card(longPressMenu: true));
    return DragReorderItem(
      key: _itemKeys.putIfAbsent(id, GlobalKey.new),
      group: _reorder,
      id: id,
      feedback: SizedBox(
        width: width,
        child: MyListCard(listInfo: info, width: width, longPressMenu: false, onPress: () {}, onMenu: (_, _) {}),
      ),
      // 触屏：长按没拖动就松手，弹出原来的长按菜单（带封面预览）
      onLongPress: () {
        final ctx = coverKey.currentContext;
        final rect = ctx == null ? null : iosMenuAnchorOf(ctx);
        if (rect == null) return;
        showMenu(rect, MyListCover(listId: info['id'], musics: getListMusicSync(info['id']), size: rect.width));
      },
      child: card(longPressMenu: false),
    );
  }
}

class MyListCard extends StatelessWidget {
  final Map<String, dynamic> listInfo;
  final double width;
  final VoidCallback onPress;

  /// 轻点「⋯」：(按钮矩形, null)；长按卡片：(封面矩形, 封面预览)。
  final void Function(Rect? anchor, Widget? preview) onMenu;

  /// 封面的 key（长按菜单从这里定位）；不给时自己建一个。
  final GlobalKey? coverKey;

  /// 长按卡片弹出菜单。可拖拽排序的卡片由 [DragReorderItem] 处理长按，这里关掉。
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
              // PC：右键在指针处弹出同一个列表菜单（导入、导出、删除等）。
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
                  // 图标只有 18pt，点按区域 40×44pt（超出 28pt 最小值，接近 44pt 默认值）；
                  // 不能用 OverflowBox 溢出：Flutter 的点按检测不会越过父级边界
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

/// 列表封面：用户自定义的图片，否则用前四首歌的封面拼成 2×2（不足四首时用第一首，空列表显示列表图标）。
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
