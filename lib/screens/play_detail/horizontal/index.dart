import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

import '../../../event/state_event.dart';
import '../../../store/common/hook.dart';
import '../../../store/common/state.dart';
import '../../../utils/native_modules/utils.dart';
import '../../../utils/native_modules/app_state.dart';
import '../../../utils/pixel_ratio.dart';
import 'components/header.dart';
import 'constant.dart';
import 'lyric.dart';
import 'more_btn/index.dart';
import 'pic.dart';
import 'desktop.dart';
import '../../../utils/platform_features.dart' show isDesktopPlatform;
import 'player/index.dart';

/// 横屏播放详情页：左侧页头、封面（带竖排功能按钮）与播放控制，右侧歌词；PC 上改用 [DesktopNowPlaying]。
///
/// 页面存在期间保持屏幕常亮；应用退到后台或打开了评论页时取消常亮，回到前台且评论页已关闭时恢复。
/// Android 用原生 app state 监听前后台，其他平台用 Flutter 的生命周期回调。
class Horizontal extends StatefulWidget {
  final String componentId;
  const Horizontal({super.key, required this.componentId});
  @override
  State<Horizontal> createState() => _HorizontalState();
}

class _HorizontalState extends State<Horizontal> with WidgetsBindingObserver {
  void Function()? _removeAppStateListener;

  void _handleNativeAppState(String state) {
    if (state == 'active') {
      if (commonState.componentIds['comment'] == null) screenkeepAwake();
    } else if (state == 'background') {
      screenUnkeepAwake();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (commonState.componentIds['comment'] == null) screenkeepAwake();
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
    screenkeepAwake();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _removeAppStateListener = nativeAppState.addChangeListener(_handleNativeAppState);
    } else {
      WidgetsBinding.instance.addObserver(this);
    }
    stateEvent.on('componentIdsUpdated', _handleComponentIdsChange);
  }

  @override
  void dispose() {
    stateEvent.off('componentIdsUpdated', _handleComponentIdsChange);
    _removeAppStateListener?.call();
    if (defaultTargetPlatform != TargetPlatform.android) {
      WidgetsBinding.instance.removeObserver(this);
    }
    screenUnkeepAwake();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) return DesktopNowPlaying(componentId: widget.componentId);
    return StatusbarHeightBuilder(
      builder: (context, statusBarHeight) => Padding(
        padding: EdgeInsets.only(top: statusBarHeight),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 45,
            child: Padding(
              padding: EdgeInsets.only(bottom: scaleSizeH(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Header(),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: marginLeft),
                  child: Stack(children: [
                    Pic(componentId: widget.componentId),
                    const Positioned(left: 0, top: 0, bottom: 0, child: MoreBtn()),
                  ]),
                ),
                const Expanded(child: Player()),
              ]),
            ),
          ),
          const Expanded(flex: 55, child: Lyric()),
        ]),
      ),
    );
  }
}
