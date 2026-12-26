/// 全部设置项的默认值，也是合法设置键的白名单。
///
/// updateSetting 合并时只接受这里已存在的键，未在此声明的键会被直接丢弃；新增设置项必须先在这里加默认值。
/// 值只能是原始类型（字符串、布尔、数字或 null）。
final Map<String, dynamic> defaultSetting = _build();

Map<String, dynamic> _build() {
  final s = <String, dynamic>{
    'version': '2.2',
    'common.isAutoTheme': true,
    // 记录日志（含同步与音乐源日志），默认关闭；关闭时既不记录也不保留任何日志。
    'common.isEnableLog': false,
    'common.langId': null,
    'common.apiSource': '',
    'common.sourceNameType': 'real',
    'common.shareType': 'file',
    // 桌面版点关闭按钮的行为：minimize 最小化（macOS 为隐藏窗口、继续在后台播放）/ exit 退出；
    // 空值按平台默认：macOS 最小化，Windows / Linux 退出（见 lib/desktop/window.dart）。
    'desktop.closeAction': '',
    // PC 歌曲表格的可选列（逗号分隔：artist 歌手、album 专辑）；标题列始终显示，
    // 时长列沿用 list.isShowInterval，文件名列沿用 list.isShowFileName。在表头右键或表头右端的列按钮中切换。
    'desktop.trackColumns': 'artist,album',
    // PC 歌曲表格拖动分隔线后的列宽，按表格类型分开保存（mylist=artist:180,album:150;local=…）；空值表示按比例分配。
    'desktop.trackColumnWidths': '',
    // PC 歌曲表格的列顺序；空值为默认顺序。
    'desktop.trackColumnOrder': '',
    'common.isAgreePact': false,
    // 启动时检查更新并提示；默认关闭，可在「设置 › Muselo」打开。
    'common.checkUpdate': false,
    'common.drawerLayoutPosition': 'left',
    // 手机竖屏左右滑动切换标签页（Android ViewPager 式）；iOS 标签栏没有这种交互，默认关闭。
    'common.homePageScroll': false,
    'common.allowProgressBarSeek': true,
    // 触感反馈总开关，IosHaptics 发出的所有触感都受它控制；桌面没有触感，设置页不显示。
    'common.haptics': true,
    'common.showBackBtn': false,
    'common.showExitBtn': true,
    'common.useSystemFileSelector': true,
    'common.alwaysKeepStatusbarHeight': false,
    'player.startupAutoPlay': false,
    'player.startupPushPlayDetailScreen': false,
    'player.togglePlayMethod': 'listLoop',
    'player.playQuality': 'flac',
    'player.isSavePlayTime': false,
    'player.volume': 1,
    'player.playbackRate': 1,
    'player.cacheSize': '1024',
    'player.cacheDir': '',
    'player.preBuffer': true,
    'player.equalizer.enable': true,
    'player.equalizer.id': 'graphic10',
    'player.timeoutExit': '',
    'player.timeoutExitPlayed': true,
    'player.isAutoCleanPlayedList': false,
    'player.isHandleAudioFocus': true,
    'player.isEnableAudioOffload': false,
    'player.isShowLyricTranslation': false,
    'player.isShowLyricRoma': false,
    'player.isShowNotificationImage': true,
    'player.isS2t': false,
    'player.isShowBluetoothLyric': false,
    'player.isShowBluetoothFullLyric': false,
    'playDetail.style.align': 'left',
    'playDetail.vertical.style.lrcFontSize': 210,
    'playDetail.horizontal.style.lrcFontSize': 220,
    'playDetail.isShowLyricProgressSetting': true,
    'desktopLyric.enable': false,
    'desktopLyric.isLock': false,
    'desktopLyric.width': 100,
    'desktopLyric.maxLineNum': 5,
    'desktopLyric.isSingleLine': false,
    'desktopLyric.showToggleAnima': true,
    'desktopLyric.position.x': 0,
    'desktopLyric.position.y': 0,
    'desktopLyric.textPosition.x': 'left',
    'desktopLyric.textPosition.y': 'top',
    'desktopLyric.style.fontSize': 180,
    'desktopLyric.style.opacity': 100,
    'desktopLyric.style.lyricUnplayColor': 'rgba(255, 255, 255, 1)',
    // 'theme' 表示跟随主题强调色（见 core/desktop_lyric.dart）。
    'desktopLyric.style.lyricPlayedColor': 'theme',
    'desktopLyric.style.lyricShadowColor': 'rgba(0, 0, 0, 0.6)',
    'search.isShowHotSearch': false,
    'search.isShowHistorySearch': false,
    'list.isClickPlayList': false,
    'list.isShowSource': true,
    'list.isShowAlbumName': false,
    'list.isShowInterval': true,
    // 显示文件名（本地与网盘歌曲）：PC 为表格的「文件名」列，手机接在歌手名后。
    'list.isShowFileName': false,
    'list.isSaveScrollLocation': true,
    'list.addMusicLocationType': 'top',
    // 手机收藏页的列表布局：grid 为封面网格，list 为一行一个。
    'list.myListLayout': 'grid',
    // 收藏页与 PC 侧边栏里隐藏的系统列表（播放列表、我的收藏）的 id，逗号分隔；见 lib/core/my_list_layout.dart。
    // 设置只保存基本类型，所以列表值都存成字符串。
    'list.hiddenSystemLists': '',
    // 播放列表、我的收藏在「我的列表」显示顺序中的下标，逗号分隔（可与自建列表一起拖动排序）。
    'list.systemListPositions': '0,1',
    'download.fileName': '歌名 - 歌手',
    // PC 版下载目录；空值为默认的「音乐/Muselo」（见 lib/core/desktop_music_dirs.dart）。
    'download.dir': '',
    'sync.enable': false,
    'theme.id': 'muselo_white',
    // light / dark / auto；空值表示来自旧版的设置，启动时按 common.isAutoTheme 与 theme.id 推导。
    'theme.mode': '',
    'theme.lightId': 'muselo_white',
    'theme.darkId': 'muselo_dark',
    'theme.hideBgDark': false,
    'theme.dynamicBg': false,
    'theme.fontShadow': false,
  };
  return s;
}
