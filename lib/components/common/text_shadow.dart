import 'package:flutter/widgets.dart';

import '../../event/state_event.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/frame.dart' show requestAnimationFrame;
import '../../store/setting/state.dart';

/// 是否给文字加阴影（设置项 theme.fontShadow，对应原 useTextShadow），文字组件监听它重绘。
final textShadowNotifier = ValueNotifier<bool>(legacyTruthy(settingState.setting['theme.fontShadow']));

/// 用当前设置初始化 [textShadowNotifier]，并在设置变化后的下一帧同步更新。
void initTextShadowListener() {
  textShadowNotifier.value = legacyTruthy(settingState.setting['theme.fontShadow']);
  stateEvent.on('configUpdated', (List<String> keys, Map<String, dynamic> setting) {
    if (!keys.contains('theme.fontShadow')) return;
    requestAnimationFrame(() {
      textShadowNotifier.value = legacyTruthy(setting['theme.fontShadow']);
    });
  });
}
