import 'package:flutter/widgets.dart';

import '../../../config/global_data.dart';
import '../../../core/common.dart';
import '../../../core/platform_availability.dart' show navAvailable, platformSourceInstalled;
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

const indexMap = ['nav_search', 'nav_songlist', 'nav_top', 'nav_love', 'nav_setting'];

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

  @override
  void initState() {
    super.initState();
    stateEvent.on('navActiveIdUpdated', _handleNavIdUpdate);
    stateEvent.on('themeUpdated', _handleHide);
    stateEvent.on('languageChanged', _handleHide);
    stateEvent.on('configUpdated', _handleConfigUpdated);
  }

  @override
  void dispose() {
    stateEvent.off('navActiveIdUpdated', _handleNavIdUpdate);
    stateEvent.off('themeUpdated', _handleHide);
    stateEvent.off('languageChanged', _handleHide);
    stateEvent.off('configUpdated', _handleConfigUpdated);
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

/// 当前可滑到的页面：没有平台源时只有收藏与设置。
List<String> _visibleIds() => [for (final id in indexMap) if (navAvailable(id)) id];

class Main extends StatefulWidget {
  const Main({super.key});
  @override
  State<Main> createState() => _MainState();
}

class _MainState extends State<Main> with SingleTickerProviderStateMixin {
  List<String> _ids = _visibleIds();
  late int _activeIndex = _indexOf(commonState.navActiveId);
  late PageController _controller = PageController(initialPage: _activeIndex);
  bool _scrollEnabled = settingState.setting['common.homePageScroll'] == true;
  late final Map<String, Widget> _pages = buildNavPages();

  int _indexOf(String id) {
    final i = _ids.indexOf(id);
    return i < 0 ? 0 : i;
  }

  /// 平台源装上或删光时页面数量变化，按当前页重建分页控制器。
  void _handleAvailability() {
    final ids = _visibleIds();
    if (ids.length == _ids.length) return;
    final old = _controller;
    setState(() {
      _ids = ids;
      _activeIndex = _indexOf(commonState.navActiveId);
      _controller = PageController(initialPage: _activeIndex);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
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
    platformSourceInstalled.addListener(_handleAvailability);
  }

  @override
  void dispose() {
    stateEvent.off('navActiveIdUpdated', _handleUpdate);
    stateEvent.off('configUpdated', _handleConfigUpdate);
    platformSourceInstalled.removeListener(_handleAvailability);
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
