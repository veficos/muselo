import 'package:flutter/widgets.dart';

import '../../../config/constant.dart' show tabBarMenus;
import '../../../config/global_data.dart';
import '../../../core/common.dart';
import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../store/common/state.dart';
import '../../../store/setting/state.dart';
import '../views/leaderboard/index.dart';
import '../views/mylist/index.dart';
import '../views/search/index.dart';
import '../views/setting/index.dart';
import '../views/song_list/index.dart';
import '../../../utils/frame.dart';
import '../../../theme/tokens/tokens.dart';

const _hideKeys = ['list.isShowAlbumName', 'list.isShowInterval', 'theme.fontShadow'];

/// 分页顺序与标签栏一致（首页、排行榜、收藏、设置、搜索），开启「左右滑动切换标签页」时滑动的方向与胶囊对得上。
/// 没有平台源时也不少页：首页、排行榜、搜索显示空状态。
final indexMap = [for (final m in tabBarMenus) m.id];

/// 再次点按已在首屏的标签时，把 [root] 里可见的竖向列表滚回顶部（iOS 标签栏行为）。
/// 各页面的列表没有统一的控制器，这里在元素树里找：只滚竖向、已经滚动过、且确实显示在本页范围内的列表
/// （收藏页移到屏幕外的歌曲列表、横向的分类条不动）。开启「减弱动态效果」时直接跳到顶部。
void scrollVisibleListsToTop(BuildContext root) {
  final rootBox = root.findRenderObject();
  if (rootBox is! RenderBox || !rootBox.hasSize) return;
  final bounds = rootBox.localToGlobal(Offset.zero) & rootBox.size;
  final reduce = MuseloMotion.reduceMotion(root);
  void visit(Element e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      final s = e.state as ScrollableState;
      final p = s.position;
      final box = e.findRenderObject();
      if (axisDirectionToAxis(s.axisDirection) == Axis.vertical &&
          p.hasPixels &&
          p.pixels > p.minScrollExtent &&
          box is RenderBox &&
          box.hasSize &&
          bounds.contains(box.localToGlobal(box.size.center(Offset.zero)))) {
        if (reduce) {
          p.jumpTo(p.minScrollExtent);
        } else {
          p.animateTo(p.minScrollExtent, duration: MuseloMotion.of(root, MuseloMotion.emphasized), curve: MuseloMotion.emphasizedCurve);
        }
      }
    }
    e.visitChildElements(visit);
  }

  root.visitChildElements(visit);
}

/// 懒加载页面：首次切换到对应导航时才创建；在设置页修改主题、语言、专辑名/时长显示或字体阴影时，
/// 卸载其它页面，下次切过去时重建。
class LazyNavPage extends StatefulWidget {
  final String navId;
  final Widget Function() builder;
  const LazyNavPage({super.key, required this.navId, required this.builder});
  @override
  State<LazyNavPage> createState() => _LazyNavPageState();
}

class _LazyNavPageState extends State<LazyNavPage> with AutomaticKeepAliveClientMixin {
  late bool _visible = commonState.navActiveId == widget.navId;
  String _currentId = commonState.navActiveId;
  Widget? _component;

  void _handleNavIdUpdate(String id) {
    _currentId = id;
    if (id == widget.navId && !_visible) {
      requestAnimationFrame(() {
        if (mounted) setState(() => _visible = true);
      });
    }
  }

  void _handleHide([dynamic _]) {
    if (widget.navId == 'nav_setting') return;
    if (_currentId != 'nav_setting') return;
    if (mounted) {
      setState(() {
        _visible = false;
        _component = null;
      });
    }
  }

  void _handleConfigUpdated(List<String> keys, Map<String, dynamic> _) {
    if (keys.any(_hideKeys.contains)) _handleHide();
  }

  void _handleScrollToTop(String id) {
    if (id == widget.navId && mounted && _visible) scrollVisibleListsToTop(context);
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('navActiveIdUpdated', _handleNavIdUpdate);
    stateEvent.on('themeUpdated', _handleHide);
    stateEvent.on('languageChanged', _handleHide);
    stateEvent.on('configUpdated', _handleConfigUpdated);
    appEvent.on('navTabScrollToTop', _handleScrollToTop);
  }

  @override
  void dispose() {
    stateEvent.off('navActiveIdUpdated', _handleNavIdUpdate);
    stateEvent.off('themeUpdated', _handleHide);
    stateEvent.off('languageChanged', _handleHide);
    stateEvent.off('configUpdated', _handleConfigUpdated);
    appEvent.off('navTabScrollToTop', _handleScrollToTop);
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_visible) return const SizedBox.shrink();
    return _component ??= widget.builder();
  }
}

Map<String, Widget> buildNavPages() => {
      'nav_search': LazyNavPage(key: const ValueKey('nav_search'), navId: 'nav_search', builder: () => const Search()),
      'nav_songlist': LazyNavPage(key: const ValueKey('nav_songlist'), navId: 'nav_songlist', builder: () => const SongList()),
      'nav_top': LazyNavPage(key: const ValueKey('nav_top'), navId: 'nav_top', builder: () => const Leaderboard()),
      'nav_love': LazyNavPage(key: const ValueKey('nav_love'), navId: 'nav_love', builder: () => const Mylist()),
      'nav_setting': LazyNavPage(key: const ValueKey('nav_setting'), navId: 'nav_setting', builder: () => const Setting()),
    };

class Main extends StatefulWidget {
  const Main({super.key});
  @override
  State<Main> createState() => _MainState();
}

class _MainState extends State<Main> with SingleTickerProviderStateMixin {
  final List<String> _ids = indexMap;
  late int _activeIndex = _indexOf(commonState.navActiveId);
  late final PageController _controller = PageController(initialPage: _activeIndex);
  bool _scrollEnabled = settingState.setting['common.homePageScroll'] == true;
  late final Map<String, Widget> _pages = buildNavPages();

  int _indexOf(String id) {
    final i = _ids.indexOf(id);
    return i < 0 ? 0 : i;
  }

  /// 点导航胶囊切页时的淡入：页面仍是瞬时跳转（不经过中间页、不触发中间页懒加载），
  /// 只把新页面从 0 淡入，避免整屏硬切。手势滑动切页不走这里。
  late final AnimationController _fade = AnimationController(vsync: this, duration: MuseloMotion.fast, value: 1);

  void _handleUpdate(String id) {
    final index = _indexOf(id);
    if (_activeIndex == index) return;
    _activeIndex = index;
    if (_controller.hasClients) _controller.jumpToPage(index);
    if (mounted && !MuseloMotion.reduceMotion(context)) _fade.forward(from: 0);
  }

  void _handleConfigUpdate(List<String> keys, Map<String, dynamic> setting) {
    if (!keys.contains('common.homePageScroll')) return;
    if (mounted) setState(() => _scrollEnabled = setting['common.homePageScroll'] == true);
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('navActiveIdUpdated', _handleUpdate);
    stateEvent.on('configUpdated', _handleConfigUpdate);
  }

  @override
  void dispose() {
    stateEvent.off('navActiveIdUpdated', _handleUpdate);
    stateEvent.off('configUpdated', _handleConfigUpdate);
    _controller.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _onPageSelected(int index) {
    _activeIndex = index;
    if (_ids[index] != commonState.navActiveId) setNavActiveId(_ids[index]);
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollStartNotification) {
      if (muselo.homePagerIdle) muselo.homePagerIdle = false;
    } else if (n is ScrollEndNotification) {
      if (!muselo.homePagerIdle) muselo.homePagerIdle = true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _fade, curve: MuseloMotion.standardCurve),
        child: PageView(
          controller: _controller,
          physics: _scrollEnabled ? const PageScrollPhysics() : const NeverScrollableScrollPhysics(),
          onPageChanged: _onPageSelected,
          children: [for (final id in _ids) _pages[id]!],
        ),
      ),
    );
  }
}
