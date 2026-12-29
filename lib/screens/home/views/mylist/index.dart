import 'package:flutter/widgets.dart';

import '../../../../components/ios/ios_edge_swipe_back.dart';
import '../../../../core/list.dart';
import '../../../../core/list_cover.dart';
import '../../../../event/app_event.dart';
import '../../../../store/list/state.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../../utils/hooks/use_back_handler.dart';
import 'list_grid.dart';
import 'music_list/index.dart';
import 'my_list/index.dart';

/// 桌面侧边栏点某个列表时发出的打开请求，收藏页收到后直接打开该列表；收藏页尚未显示时，显示后再处理。
///
/// 值为（列表 id, 序号, 是否跳过网格），id 为 null 表示回到网格。序号保证同一个列表连点两次也会触发通知。
/// 收藏页处理后会把它置回 null。
final ValueNotifier<(Object?, int, bool)?> myListOpenRequest = ValueNotifier(null);

/// 收藏页当前打开的列表 id；显示网格或收藏页已销毁时为 null。桌面侧边栏用它高亮对应的列表。
final ValueNotifier<Object?> myListOpenedId = ValueNotifier(null);

int _openSeq = 0;

/// 打开收藏页里的某个列表，供桌面侧边栏使用；调用方负责先切到收藏页。
///
/// [skipGrid] 用于侧边栏展开时：列表都已列在侧边栏里，网格是多余的一层，返回时直接回到上一个页面，不经过网格。
void requestOpenMyList(Object? id, {bool skipGrid = false}) => myListOpenRequest.value = (id, ++_openSeq, skipGrid);

/// 回到「我的列表」网格，用于桌面侧边栏在列表打开时点「收藏」。
void requestCloseMyList() => requestOpenMyList(null);

/// 收藏页：首屏是列表网格，点开某个列表后歌曲列表从右侧推入；可点返回、按系统返回键或从左边缘右滑回到网格。
class Mylist extends StatefulWidget {
  const Mylist({super.key});
  @override
  State<Mylist> createState() => _MylistState();
}

class _MylistState extends State<Mylist> with SingleTickerProviderStateMixin {
  final _myListKey = GlobalKey<MyListState>();
  final _musicListKey = GlobalKey<MusicListState>();

  // 推入进度：0 为网格，1 为歌曲列表；右滑返回时随手指连续变化。
  late final AnimationController _push = AnimationController(vsync: this, duration: MuseloMotion.standard);
  bool _detail = false;

  // 当前列表是从展开的侧边栏打开的：返回时交给桌面导航回到上一个页面，不退回网格。
  bool _skipGrid = false;

  void _open(Map<String, dynamic> listInfo) {
    _skipGrid = false;
    setActiveList(listInfo['id']);
    _show(true);
  }

  void _close() {
    if (!mounted || !_detail) return;
    _musicListKey.currentState?.reset();
    _show(false);
  }

  void _show(bool detail) {
    if (!detail) _skipGrid = false;
    if (_detail != detail) setState(() => _detail = detail);
    myListOpenedId.value = detail ? listState.activeListId : null;
    final reduce = MuseloMotion.reduceMotion(context);
    if (reduce) {
      _push.value = detail ? 1 : 0;
    } else {
      _push.animateTo(detail ? 1 : 0, duration: MuseloMotion.of(context, MuseloMotion.standard), curve: Curves.easeOutCubic);
    }
  }

  // 定位到正在播放的歌曲时需要先显示歌曲列表。
  void _handleJumpListPosition() {
    if (mounted && !_detail) _show(true);
  }

  // 再次点按「收藏」标签：打开着某个列表时退回网格（顺带退出多选）；已在网格时不处理，交给标签页容器滚回顶部。
  void _handleReselect(TabReselect r) {
    if (r.id != 'nav_love' || !mounted || !_detail) return;
    r.handled = true;
    _close();
  }

  // 从左边缘右滑返回（iOS 导航的标准手势）越过阈值松手时调用；动画已由手势驱动到位，这里只同步状态。
  void _onSwipeBack() {
    _musicListKey.currentState?.reset();
    setState(() => _detail = false);
    myListOpenedId.value = null;
  }

  @override
  void initState() {
    super.initState();
    myListOpenRequest.addListener(_handleOpenRequest);
    if (myListOpenRequest.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleOpenRequest());
    }
    appEvent.on('jumpListPosition', _handleJumpListPosition);
    appEvent.on('navTabReselected', _handleReselect);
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
    if (_detail && listState.activeListId == info['id']) {
      _skipGrid = request.$3;
      return;
    }
    _musicListKey.currentState?.reset();
    _open(info);
    _skipGrid = request.$3;
  }

  // 停用（切走收藏页）后不再接收打开请求。否则同一帧里新挂上的收藏页拿不到请求，
  // 而旧实例又会在已停用的 context 上打开列表并抛错。
  @override
  void deactivate() {
    myListOpenRequest.removeListener(_handleOpenRequest);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    myListOpenRequest.addListener(_handleOpenRequest);
  }

  @override
  void dispose() {
    myListOpenRequest.removeListener(_handleOpenRequest);
    if (myListOpenedId.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => myListOpenedId.value = null);
    appEvent.off('jumpListPosition', _handleJumpListPosition);
    appEvent.off('navTabReselected', _handleReselect);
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
        if (_skipGrid) return false;
        _close();
        return true;
      },
      child: Stack(children: [
        // 网格：歌曲列表推入时网格略向左移并淡出（iOS 推入转场的视差）。歌曲列表没有实底（要透出主题背景），
        // 所以网格必须完全淡出，否则会透到歌曲列表下面。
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
              // 显示网格时歌曲列表仍挂在树上（移到屏幕外），以保留滚动位置和事件监听。
              builder: (context, child) => FractionalTranslation(translation: Offset((rtl ? -1 : 1) * (1 - _push.value), 0), child: child),
              child: MusicList(
                key: _musicListKey,
                onBack: _close,
                onShowListMenu: (anchor, onSelectSongs) => _myListKey.currentState?.showActiveMenu(anchor, onSelectSongs),
              ),
            ),
          ),
        ),
        // 左边缘 20pt 宽的右滑返回区。
        if (_detail) IosEdgeSwipeBack(controller: _push, onBack: _onSwipeBack),
        MyList(key: _myListKey),
      ]),
    );
  }
}
