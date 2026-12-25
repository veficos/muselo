import 'package:flutter/foundation.dart';

import '../config/constant.dart' show NavMenu, navMenus;
import '../store/user_api/event.dart' as user_api_event;
import '../store/user_api/state.dart' as user_api;
import '../utils/music_sdk/api_source.dart' show userApiKindOf;

/// 依赖平台源的页面：在线搜索、歌单、排行榜（这些接口都由平台源脚本提供）。
const platformNavIds = {'nav_search', 'nav_songlist', 'nav_top'};

/// 是否安装了平台源。
///
/// 没有时 [platformNavIds] 这几页照常留在标签栏/侧边栏里（遵循 HIG 的 tab bar 规范：内容不可用时也不隐藏
/// 或禁用标签），由页面显示「还没有平台源」的空状态并引导去添加。
/// 按已安装的脚本判断，而不是等脚本初始化完成，所以启动时不会先闪一下空状态。
final ValueNotifier<bool> platformSourceInstalled = ValueNotifier(false);

/// 导航页 [id] 当前是否需要显示「还没有平台源」的空状态。
bool needsPlatformSource(String id) => !platformSourceInstalled.value && platformNavIds.contains(id);

void _update([dynamic _]) {
  platformSourceInstalled.value = user_api.state.list.any((a) => userApiKindOf(a) == 'platform');
}

/// 立即计算一次 [platformSourceInstalled]，并在源列表变化时更新。
void initPlatformAvailability() {
  _update();
  user_api_event.event.on('list_changed', _update);
}

/// 可见的导航页面（桌面侧边栏、快捷键用）。不再按平台源过滤，标签不会因内容不可用而消失。
List<NavMenu> get visibleNavMenus => navMenus;

/// PC 侧边栏顶部、以及 ⌘1… / Ctrl+1… 对应的页面：不含设置（用 ⌘,）和「收藏」（歌单直接列在侧边栏里）。
List<NavMenu> get desktopNavMenus => [
  for (final m in visibleNavMenus)
    if (m.id != 'nav_setting' && m.id != 'nav_love') m,
];
