import 'package:flutter/foundation.dart';

import '../config/constant.dart' show NavMenu, navMenus;
import '../store/user_api/event.dart' as user_api_event;
import '../store/user_api/state.dart' as user_api;
import '../utils/music_sdk/api_source.dart' show userApiKindOf;

/// 首页歌单、排行榜与在线搜索依赖平台源（搜索、歌单、排行榜接口都由平台源脚本提供）。
const platformNavIds = {'nav_search', 'nav_songlist', 'nav_top'};

/// 是否装了平台源。没有时 [platformNavIds] 这几页照常留在标签栏 / 侧边栏里（HIG tab-bars：内容不可用时
/// 也不隐藏或禁用标签），页面本身显示「还没有平台源」的空状态并引导去添加。
/// 按已安装的脚本判断而不是等脚本初始化完，启动时不会先闪一下空状态。
final ValueNotifier<bool> platformSourceInstalled = ValueNotifier(false);

/// [id] 页面现在是否需要显示「还没有平台源」的空状态。
bool needsPlatformSource(String id) => !platformSourceInstalled.value && platformNavIds.contains(id);

void _update([dynamic _]) {
  platformSourceInstalled.value = user_api.state.list.any((a) => userApiKindOf(a) == 'platform');
}

/// 跟随源列表更新 [platformSourceInstalled]。
void initPlatformAvailability() {
  _update();
  user_api_event.event.on('list_changed', _update);
}

/// 导航页面（桌面侧边栏、快捷键）。不再按平台源过滤：标签不因内容不可用而消失。
List<NavMenu> get visibleNavMenus => navMenus;

/// PC 侧边栏顶部与 ⌘1…/Ctrl+1… 对应的页面：不含设置（⌘,）与「收藏」（歌单直接列在侧边栏里）。
List<NavMenu> get desktopNavMenus => [
  for (final m in visibleNavMenus)
    if (m.id != 'nav_setting' && m.id != 'nav_love') m,
];
