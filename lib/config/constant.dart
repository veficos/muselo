const headerHeight = 42.0;
const listItemHeight = 60.0;

class SplitChar {
  static const dislikeName = '@';
  static const dislikeNameAlias = '#';
}

class ListIds {
  static const defaultList = 'default';
  static const love = 'love';
  static const temp = 'temp';
  static const download = 'download';
  static const String? playLater = null;
}

class ComponentIds {
  static const home = 'home';
  static const playDetail = 'playDetail';
  static const songlistDetail = 'songlistDetail';
  static const comment = 'comment';
}

class StorageDataPrefix {
  static const setting = '@setting_v1';
  static const userList = '@user_list';
  static const viewPrevState = '@view_prev_state';
  static const list = '@list__';
  static const listScrollPosition = '@list_scroll_position';
  static const listPrevSelectId = '@list_prev_select_id';
  static const lyric = '@lyric__';
  static const musicUrl = '@music_url__';
  static const musicOtherSource = '@music_other_source__';
  static const playInfo = '@play_info';
  static const syncAuthKey = '@sync_auth_key';
  static const syncHost = '@sync_host';
  static const syncHostHistory = '@sync_host_history';
  static const openStoragePath = '@open_storage_path';
  static const notificationTipEnable = '@notification_tip_enable';
  static const ignoringBatteryOptimizationTipEnable = '@ignoring_battery_optimization_tip_enable';
  static const searchHistoryList = '@search_history_list';
  static const listUpdateInfo = '@list_update_info';
  static const ignoreVersion = '@ignore_version';
  static const ignoreVersionFailTipTimeKey = '@ignore_version_fail_tip_time';
  static const leaderboardSetting = '@leaderboard_setting';
  static const songListSetting = '@songist_setting';
  static const searchSetting = '@search_setting';
  static const fontSize = '@font_size';
  static const theme = '@theme';
  static const cheatTip = '@cheat_tip';
  static const remoteLyricTip = '@remote_lyric_tip';
  static const dislikeList = '@dislike_list';
  static const userApi = '@user_api__';
  static const musicRepo = '@music_repo';
  static const musicRepoDefault = '@music_repo_default';
  static const appearanceThemes = '@appearance_themes';
  static const appearanceOptions = '@appearance_options';
  static const appearanceCache = '@appearance_cache';
  static const equalizerScripts = '@equalizer_scripts';
  static const equalizerOptions = '@equalizer_options';
  static const equalizerRepos = '@equalizer_repos';
  static const equalizerCache = '@equalizer_cache';
  static const equalizerDefaultRepo = '@equalizer_default_repo';
}

class StorageDataPrefixOld {
  static const setting = '@setting';
  static const list = '@list__';
  static const listPosition = '@listposition__';
  static const listSort = '@listsort__';
  static const playInfo = '@play_info';
}

const appProviderName = 'com.muselo.app.provider';

class NavMenu {
  final String id;
  const NavMenu(this.id);
}

/// 一级页面：首页（歌单）、排行榜、收藏（我的列表）、设置。桌面侧边栏与快捷键用这份；
/// 桌面的搜索在窗口顶栏的搜索框里，不占侧边栏。
const navMenus = [
  NavMenu('nav_songlist'),
  NavMenu('nav_top'),
  NavMenu('nav_love'),
  NavMenu('nav_setting'),
];

/// 手机竖屏分页的顺序：搜索在首页左边（从首页右上角的搜索按钮进入，向右滑也能回到首页），
/// 后面是底部导航胶囊里的四个标签 [navMenus]。搜索不在标签栏里。
const pagerNavIds = [
  'nav_search',
  'nav_songlist',
  'nav_top',
  'nav_love',
  'nav_setting',
];

const museloFileExtRxp = ['json', 'muselomc', 'bin'];
const userApiSourceFileExtRxp = ['js'];

class MusicToggleMode {
  static const listLoop = 'listLoop';
  static const random = 'random';

  /// 假随机：列表中的歌曲都播放过一次后才会重复（见 core/player/shuffle_rounds.dart）
  static const shuffle = 'shuffle';
  static const list = 'list';
  static const singleLoop = 'singleLoop';
  static const none = 'none';
}

const musicToggleModeList = [
  MusicToggleMode.listLoop,
  MusicToggleMode.random,
  MusicToggleMode.shuffle,
  MusicToggleMode.list,
  MusicToggleMode.singleLoop,
  MusicToggleMode.none,
];

class DefaultSetting {
  static Map<String, dynamic> get leaderboard => {'source': 'kw', 'boardId': 'kw__16'};
  static Map<String, dynamic> get songList => {'source': 'kw', 'sortId': 'new', 'tagName': '', 'tagId': ''};
  static Map<String, dynamic> get search => {'temp_source': 'kw', 'source': 'all', 'type': 'music'};
  static Map<String, dynamic> get viewPrevState => {'id': 'nav_songlist'};
}
