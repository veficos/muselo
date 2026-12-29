// 全局常量：列表 id、组件 id、本地存储键前缀、导航顺序、播放模式与各页面的默认状态。

/// 旧版页头高度（pt）。
const headerHeight = 42.0;
/// 歌曲列表行的设计高度（pt，使用时经 scaleSizeH 缩放）。
const listItemHeight = 60.0;

/// 「不喜欢」规则中的分隔符：`歌名@歌手`，`#` 为别名写法。
class SplitChar {
  static const dislikeName = '@';
  static const dislikeNameAlias = '#';
}

/// 内置列表的 id。
class ListIds {
  static const defaultList = 'default';
  static const love = 'love';
  static const temp = 'temp';
  static const download = 'download';
  /// 「稍后播放」临时队列没有真正的列表，以 null 作为 listId。
  static const String? playLater = null;
}

/// 需要按页面区分状态的组件 id。
class ComponentIds {
  static const home = 'home';
  static const playDetail = 'playDetail';
  static const songlistDetail = 'songlistDetail';
  static const comment = 'comment';
}

/// 本地持久化存储的键或键前缀（以 `__` 结尾的会再拼上具体 id）。
///
/// 这些字符串是磁盘上的数据格式，改名会丢失用户已有数据；其中 `@songist_setting` 的拼写错误也是历史遗留，不能修正。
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
  static const searchMusicHistory = '@search_music_history';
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
  // 下面两个键沿用旧名（music_repo），保证已订阅的仓库与引导状态在改名后不受影响。
  static const sourceRepo = '@music_repo';
  static const sourceRepoGuideDone = '@music_repo_default';
  static const appearanceThemes = '@appearance_themes';
  static const appearanceOptions = '@appearance_options';
  static const appearanceCache = '@appearance_cache';
  static const equalizerScripts = '@equalizer_scripts';
  static const equalizerOptions = '@equalizer_options';
  static const equalizerCache = '@equalizer_cache';
}

/// Android FileProvider 的 authority，须与原生清单中的声明一致。
const appProviderName = 'com.muselo.app.provider';

/// 导航菜单项，[id] 同时是 i18n key。
class NavMenu {
  final String id;
  const NavMenu(this.id);
}

/// 一级页面：首页（歌单）、排行榜、收藏（我的列表）、设置，供桌面侧边栏与快捷键使用。
/// 桌面的搜索在窗口顶栏的搜索框中，不占侧边栏位置。
const navMenus = [
  NavMenu('nav_songlist'),
  NavMenu('nav_top'),
  NavMenu('nav_love'),
  NavMenu('nav_setting'),
];

/// 手机竖屏分页的顺序：搜索位于首页左侧（从首页右上角的搜索按钮进入，向右滑也能回到首页），
/// 其后是底部导航胶囊中的四个标签 [navMenus]。搜索不在标签栏里。
const pagerNavIds = [
  'nav_search',
  'nav_songlist',
  'nav_top',
  'nav_love',
  'nav_setting',
];

/// 可导入的备份 / 列表文件扩展名。
const museloFileExtRxp = ['json', 'muselomc', 'bin'];
/// 可导入的自定义源脚本扩展名。
const userApiSourceFileExtRxp = ['js'];

/// 播放顺序模式，值即设置项 `player.togglePlayMethod` 的取值。
class MusicToggleMode {
  static const listLoop = 'listLoop';
  static const random = 'random';

  /// 假随机：列表中所有歌曲都播放过一次后才会重复（见 core/player/shuffle_rounds.dart）。
  static const shuffle = 'shuffle';
  static const list = 'list';
  static const singleLoop = 'singleLoop';
  static const none = 'none';
}

/// 播放模式按钮的切换顺序。
const musicToggleModeList = [
  MusicToggleMode.listLoop,
  MusicToggleMode.random,
  MusicToggleMode.shuffle,
  MusicToggleMode.list,
  MusicToggleMode.singleLoop,
  MusicToggleMode.none,
];

/// 首页歌单、排行榜、搜索等页面首次使用时的默认状态；每次访问返回新的 Map，可放心修改。
class DefaultSetting {
  static Map<String, dynamic> get leaderboard => {'source': 'kw', 'boardId': 'kw__16'};
  static Map<String, dynamic> get songList => {'source': 'kw', 'sortId': 'new', 'tagName': '', 'tagId': ''};
  static Map<String, dynamic> get search => {'temp_source': 'kw', 'source': 'all', 'type': 'music'};
  static Map<String, dynamic> get viewPrevState => {'id': 'nav_songlist'};
}
