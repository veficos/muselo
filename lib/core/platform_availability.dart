import 'package:flutter/foundation.dart';

import '../config/constant.dart' show NavMenu, navMenus;
import '../store/user_api/event.dart' as user_api_event;
import '../store/user_api/state.dart' as user_api;
import '../utils/music_sdk/api_source.dart' show userApiKindOf;

/// 首页歌单、排行榜与在线搜索依赖平台源（搜索、歌单、排行榜接口都由平台源脚本提供）。
const platformNavIds = {'nav_search', 'nav_songlist', 'nav_top'};

/// 是否装了平台源：没有时首页歌单、排行榜与在线搜索不显示，只剩收藏（我的列表、本地音乐、网盘）与设置。
/// 按已安装的脚本判断而不是等脚本初始化完，启动时导航不会闪一下。
final ValueNotifier<bool> platformSourceInstalled = ValueNotifier(false);

/// 没有平台源时打开的页面。
const fallbackNavId = 'nav_love';

/// [id] 页面当前是否可用。
bool navAvailable(String id) => platformSourceInstalled.value || !platformNavIds.contains(id);

void _update([dynamic _]) {
  platformSourceInstalled.value = user_api.state.list.any((a) => userApiKindOf(a) == 'platform');
}

/// 跟随源列表更新 [platformSourceInstalled]。
void initPlatformAvailability() {
  _update();
  user_api_event.event.on('list_changed', _update);
}

/// 当前可用的导航页面（底部导航胶囊、桌面侧边栏）。
List<NavMenu> get visibleNavMenus => [for (final m in navMenus) if (navAvailable(m.id)) m];
