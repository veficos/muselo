import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

import '../../../components/glass/glass_segmented.dart';
import '../../../lang/i18n.dart';
import '../../../theme/tokens/tokens.dart';

import '../../../event/state_event.dart';
import '../../../store/common/state.dart';
import '../../../utils/native_modules/utils.dart';
import '../../../utils/native_modules/app_state.dart';
import 'components/header.dart';
import 'lyric.dart';
import 'pic.dart';
import 'player/index.dart';

/// 让 PageView 中切走的页面保持存活，切回时不重建（歌词滚动位置、封面状态得以保留）。
class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});
  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// 歌词页懒加载：第一次切到歌词页时才构建歌词列表，之后一直保留。
class _LyricPage extends StatefulWidget {
  final int activeIndex;
  const _LyricPage({required this.activeIndex});
  @override
  State<_LyricPage> createState() => _LyricPageState();
}

class _LyricPageState extends State<_LyricPage> {
  bool _inited = false;
  @override
  Widget build(BuildContext context) {
    if (widget.activeIndex == 1) _inited = true;
    return _inited ? const Lyric() : const SizedBox.shrink();
  }
}

/// 竖屏播放详情页：页头、封面 / 歌词分段切换（PageView 左右滑动），底部播放控制。
///
/// 只有停在歌词页时才保持屏幕常亮；应用退到后台或打开评论页时取消常亮。
/// Android 用原生 app state 监听前后台，其他平台用 Flutter 的生命周期回调。
class Vertical extends StatefulWidget {
  final String componentId;

  /// 初始页：0 为封面，1 为歌词。
  final int initialPage;
  const Vertical({super.key, required this.componentId, this.initialPage = 0});
  @override
  State<Vertical> createState() => _VerticalState();
}

class _VerticalState extends State<Vertical> with WidgetsBindingObserver {
  void Function()? _removeAppStateListener;

  void _handleNativeAppState(String state) {
    if (state == 'active') {
      if (_showLyric && commonState.componentIds['comment'] == null) screenkeepAwake();
    } else if (state == 'background') {
      screenUnkeepAwake();
    }
  }

  late int _pageIndex = widget.initialPage == 1 ? 1 : 0;
  late bool _showLyric = _pageIndex == 1;
  late final PageController _pageController = PageController(initialPage: _pageIndex);

  // 系统开启「减弱动态效果」时 MuseloMotion 返回零时长，此时直接跳页。
  void _selectPage(int page) {
    if (page == _pageIndex || !_pageController.hasClients) return;
    final duration = MuseloMotion.of(context, MuseloMotion.standard);
    if (duration == Duration.zero) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(page, duration: duration, curve: MuseloMotion.standardCurve);
    }
  }

  void _onPageSelected(int position) {
    setState(() => _pageIndex = position);
    _showLyric = position == 1;
    if (_showLyric) {
      screenkeepAwake();
    } else {
      screenUnkeepAwake();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_showLyric && commonState.componentIds['comment'] == null) screenkeepAwake();
        break;
      case AppLifecycleState.paused:
        screenUnkeepAwake();
        break;
      default:
        break;
    }
  }

  void _handleComponentIdsChange(dynamic ids) {
    if ((ids as Map)['comment'] != null) {
      screenUnkeepAwake();
    } else if ((defaultTargetPlatform == TargetPlatform.android
        ? nativeAppState.currentState == 'active'
        : WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)) {
      screenkeepAwake();
    }
  }

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _removeAppStateListener = nativeAppState.addChangeListener(_handleNativeAppState);
    } else {
      WidgetsBinding.instance.addObserver(this);
    }
    stateEvent.on('componentIdsUpdated', _handleComponentIdsChange);
    if (_showLyric) screenkeepAwake();
  }

  @override
  void dispose() {
    stateEvent.off('componentIdsUpdated', _handleComponentIdsChange);
    _removeAppStateListener?.call();
    if (defaultTargetPlatform != TargetPlatform.android) {
      WidgetsBinding.instance.removeObserver(this);
    }
    screenUnkeepAwake();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Header(),
      Padding(
        padding: EdgeInsets.only(top: MuseloSpace.xs, bottom: MuseloSpace.xs),
        child: Center(
          child: GlassSegmented<int>(
            values: const [0, 1],
            selected: _pageIndex,
            labelOf: (i) => context.t(i == 0 ? 'play_detail_tab_cover' : 'play_detail_tab_lyric'),
            onChanged: _selectPage,
            height: 30,
            itemMinWidth: 80,
          ),
        ),
      ),
      Expanded(
        child: PageView(
          controller: _pageController,
          onPageChanged: _onPageSelected,
          children: [
            _KeepAlive(child: Pic(componentId: widget.componentId)),
            _KeepAlive(child: _LyricPage(activeIndex: _pageIndex)),
          ],
        ),
      ),
      const Player(),
    ]);
  }
}
