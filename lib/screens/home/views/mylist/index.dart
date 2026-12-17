import 'package:flutter/widgets.dart';

import '../../../../core/list.dart';
import '../../../../core/list_cover.dart';
import '../../../../event/app_event.dart';
import '../../../../store/list/state.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../../utils/hooks/use_back_handler.dart';
import 'list_grid.dart';
import 'music_list/index.dart';
import 'my_list/index.dart';

/// 桌面侧边栏点某个列表时发出的请求：收藏页收到后直接打开该列表（收藏页尚未显示时，显示后再打开）。
/// 值为 (列表 id, 序号)，序号保证同一个列表连点两次也会触发。
final ValueNotifier<(Object?, int)?> myListOpenRequest = ValueNotifier(null);

/// 收藏页当前打开的列表 id；显示网格或收藏页不在屏幕上时为 null。桌面侧边栏用它高亮对应的列表。
final ValueNotifier<Object?> myListOpenedId = ValueNotifier(null);

int _openSeq = 0;

/// 打开收藏页里的某个列表（桌面侧边栏用）。调用方负责先切到收藏页。
void requestOpenMyList(Object? id) => myListOpenRequest.value = (id, ++_openSeq);

/// 回到「我的列表」网格（桌面侧边栏在列表打开时点「收藏」）。
void requestCloseMyList() => requestOpenMyList(null);

/// 收藏页：首屏是列表网格，点开某个列表后歌曲列表从右侧推入（可点返回或从左边缘右滑返回网格）。
class Mylist extends StatefulWidget {
  const Mylist({super.key});
  @override
  State<Mylist> createState() => _MylistState();
}

class _MylistState extends State<Mylist> with SingleTickerProviderStateMixin {
  final _myListKey = GlobalKey<MyListState>();
  final _musicListKey = GlobalKey<MusicListState>();

  /// 0 = 网格，1 = 歌曲列表；右滑返回时随手指连续变化。
  late final AnimationController _push = AnimationController(vsync: this, duration: MuseloMotion.standard);
  bool _detail = false;

  void _open(Map<String, dynamic> listInfo) {
    setActiveList(listInfo['id']);
    _show(true);
  }

  void _close() {
    if (!mounted || !_detail) return;
    _musicListKey.currentState?.reset();
    _show(false);
  }

  void _show(bool detail) {
    if (_detail != detail) setState(() => _detail = detail);
    myListOpenedId.value = detail ? listState.activeListId : null;
    final reduce = MuseloMotion.reduceMotion(context);
    if (reduce) {
      _push.value = detail ? 1 : 0;
    } else {
      _push.animateTo(detail ? 1 : 0, duration: MuseloMotion.of(context, MuseloMotion.standard), curve: Curves.easeOutCubic);
    }
  }

  /// 定位到正在播放的歌曲时需要显示歌曲列表
  void _handleJumpListPosition() {
    if (mounted && !_detail) _show(true);
  }

  // —— 从左边缘右滑返回（iOS 导航的标准手势）——
  double _dragWidth = 1;

  void _onDragStart(DragStartDetails d) {
    _dragWidth = context.size?.width ?? 1;
    _push.stop();
  }

  /// [dx] 为朝「返回」方向（LTR 向右）的位移。
  void _onDragUpdate(double dx) {
    _push.value = (_push.value - dx / _dragWidth).clamp(0.0, 1.0);
  }

  /// [v] 为朝「返回」方向的速度。
  void _onDragEnd(double v) {
    final back = v > 300 || (v > -300 && _push.value < 0.5);
    if (back) {
      _musicListKey.currentState?.reset();
      setState(() => _detail = false);
      myListOpenedId.value = null;
      _push.animateTo(0, duration: MuseloMotion.fast, curve: Curves.easeOut);
    } else {
      _push.animateTo(1, duration: MuseloMotion.fast, curve: Curves.easeOut);
    }
  }

  @override
  void initState() {
    super.initState();
    myListOpenRequest.addListener(_handleOpenRequest);
    if (myListOpenRequest.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleOpenRequest());
    }
    appEvent.on('jumpListPosition', _handleJumpListPosition);
    initListCovers().then((_) => pruneListCovers(listState.allList.map((l) => l['id'])));
  }

  void _handleOpenRequest() {
    final request = myListOpenRequest.value;
    if (request == null || !mounted) return;
    myListOpenRequest.value = null;
    if (request.$1 == null) {
      _close();
      return;
    }
    final info = listState.allList.where((l) => l['id'] == request.$1).firstOrNull;
    if (info == null) return;
    if (_detail && listState.activeListId == info['id']) return;
    _musicListKey.currentState?.reset();
    _open(info);
  }

  @override
  void dispose() {
    myListOpenRequest.removeListener(_handleOpenRequest);
    if (myListOpenedId.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => myListOpenedId.value = null);
    appEvent.off('jumpListPosition', _handleJumpListPosition);
    _push.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return BackHandler(
      onBack: () {
        if (!_detail || appEvent.getNavActiveId?.call() != 'nav_love') return false;
        if (_musicListKey.currentState?.handleBack() ?? false) return true;
        _close();
        return true;
      },
      child: Stack(children: [
        // 网格：歌曲列表推入时略向左移并淡出（iOS 推入转场的视差）。歌曲列表没有实底（要透出主题背景），
        // 所以网格必须完全淡出，否则会透到歌曲列表下面
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _detail,
            child: AnimatedBuilder(
              animation: _push,
              builder: (context, child) => FractionalTranslation(
                translation: Offset((rtl ? 0.3 : -0.3) * _push.value, 0),
                child: Opacity(opacity: (1 - _push.value).clamp(0.0, 1.0), child: child),
              ),
              child: TickerMode(
                enabled: !_detail,
                child: MyListGrid(
                  onOpen: _open,
                  onShowMenu: (info, index, {anchor, preview}) => _myListKey.currentState?.showMenu(info, index, anchor: anchor, preview: preview),
                  onCreate: () => _myListKey.currentState?.showCreate(listState.userList.length),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_detail,
            child: AnimatedBuilder(
              animation: _push,
              // 网格状态下歌曲列表仍挂在树上（移到屏幕外），保留滚动位置与事件监听
              builder: (context, child) => FractionalTranslation(translation: Offset((rtl ? -1 : 1) * (1 - _push.value), 0), child: child),
              child: MusicList(
                key: _musicListKey,
                onBack: _close,
                onShowListMenu: (anchor, onSelectSongs) => _myListKey.currentState?.showActiveMenu(anchor, onSelectSongs),
              ),
            ),
          ),
        ),
        // 左边缘 20pt 的右滑返回区
        if (_detail)
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 20,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _onDragStart,
              onHorizontalDragUpdate: (d) => _onDragUpdate(rtl ? -d.primaryDelta! : d.primaryDelta!),
              onHorizontalDragEnd: (d) => _onDragEnd(rtl ? -(d.primaryVelocity ?? 0) : d.primaryVelocity ?? 0),
            ),
          ),
        MyList(key: _myListKey),
      ]),
    );
  }
}
