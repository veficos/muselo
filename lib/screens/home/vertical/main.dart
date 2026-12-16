import 'package:flutter/widgets.dart';

import '../../../config/global_data.dart';
import '../../../core/common.dart';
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

const viewMap = {'nav_search': 0, 'nav_songlist': 1, 'nav_top': 2, 'nav_love': 3, 'nav_setting': 4};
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

List<Widget> buildNavPages() => [
      LazyNavPage(key: const ValueKey('nav_search'), navId: 'nav_search', builder: () => const Search()),
      LazyNavPage(key: const ValueKey('nav_songlist'), navId: 'nav_songlist', builder: () => const SongList()),
      LazyNavPage(key: const ValueKey('nav_top'), navId: 'nav_top', builder: () => const Leaderboard()),
      LazyNavPage(key: const ValueKey('nav_love'), navId: 'nav_love', builder: () => const Mylist()),
      LazyNavPage(key: const ValueKey('nav_setting'), navId: 'nav_setting', builder: () => const Setting()),
    ];

class Main extends StatefulWidget {
  const Main({super.key});
  @override
  State<Main> createState() => _MainState();
}

class _MainState extends State<Main> with SingleTickerProviderStateMixin {
  late int _activeIndex = viewMap[commonState.navActiveId] ?? 0;
  late final PageController _controller = PageController(initialPage: _activeIndex);
  bool _scrollEnabled = settingState.setting['common.homePageScroll'] == true;
  late final List<Widget> _pages = buildNavPages();

  /// 点导航胶囊切页时的淡入：页面仍是瞬时跳转（不经过中间页、不触发中间页懒加载），
  /// 只把新页面从 0 淡入，避免整屏硬切。手势滑动切页不走这里。
  late final AnimationController _fade = AnimationController(vsync: this, duration: MuseloMotion.fast, value: 1);

  void _handleUpdate(String id) {
    final index = viewMap[id] ?? 0;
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
    if (_activeIndex != viewMap[commonState.navActiveId]) setNavActiveId(indexMap[index]);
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
          children: _pages,
        ),
      ),
    );
  }
}
