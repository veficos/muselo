final Map<String, dynamic> defaultSetting = _build();

Map<String, dynamic> _build() {
  final s = <String, dynamic>{
    'version': '2.2',
    'common.isAutoTheme': true,
    // 记录日志（含同步与音乐源日志），默认关闭；关闭时不记录也不保留任何日志
    'common.isEnableLog': false,
    'common.langId': null,
    'common.apiSource': '',
    'common.sourceNameType': 'real',
    'common.shareType': 'file',
    // 桌面版点关闭按钮时：minimize 最小化（macOS 为隐藏窗口、继续在后台播放）/ exit 退出；
    // 空值按平台默认：macOS 最小化，Windows / Linux 退出（见 lib/desktop/window.dart）。
    'desktop.closeAction': '',
    // PC 歌曲表格显示的可选列（逗号分隔：artist 歌手、album 专辑）；标题总是显示，
    // 时长列沿用 list.isShowInterval，文件名列沿用 list.isShowFileName。在表头右键或表头右端的列按钮里切换。
    'desktop.trackColumns': 'artist,album',
    // PC 歌曲表格拖动分隔线调整过的列宽，按表格类型分开（mylist=artist:180,album:150;local=…）；空为按比例分配。
    'desktop.trackColumnWidths': '',
    'desktop.trackColumnOrder': '',
    'common.isAgreePact': false,
    // 启动时检查更新并提示；默认关闭，可在「设置 › Muselo」打开
    'common.checkUpdate': false,
    'common.autoHidePlayBar': true,
    'common.drawerLayoutPosition': 'left',
    // 手机竖屏左右滑动切换标签页（Android ViewPager 式），iOS 标签栏不这样做，默认关闭；旧默认值见 migrate_setting.dart
    'common.homePageScroll': false,
    'common.homePageScrollOffDefault': true,
    'common.allowProgressBarSeek': true,
    // 触感反馈总开关（IosHaptics 与所有 HapticFeedback 调用都受它控制）；桌面没有触感，不显示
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
    // 迁移标记：均衡器与「拖动歌词调整进度」的默认值由关改为开，已迁移过（见 migrateSetting）
    'common.eqLyricSeekOnDefault': true,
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
    // 'theme'：跟随主题强调色（见 core/desktop_lyric.dart）。
    'desktopLyric.style.lyricPlayedColor': 'theme',
    'desktopLyric.style.lyricShadowColor': 'rgba(0, 0, 0, 0.6)',
    'search.isShowHotSearch': false,
    'search.isShowHistorySearch': false,
    'list.isClickPlayList': false,
    'list.isShowSource': true,
    'list.isShowAlbumName': false,
    'list.isShowInterval': true,
    // 显示文件名（本地与网盘歌曲）：PC 为表格的「文件名」列，手机在歌手名后面。
    'list.isShowFileName': false,
    'list.isSaveScrollLocation': true,
    'list.addMusicLocationType': 'top',
    'download.fileName': '歌名 - 歌手',
    // PC 版下载目录；空值为默认的「音乐/Muselo」（见 lib/core/desktop_music_dirs.dart）。
    'download.dir': '',
    'sync.enable': false,
    'theme.id': 'muselo_white',
    // light / dark / auto；空值表示旧版设置，启动时按 common.isAutoTheme 与 theme.id 推导。
    'theme.mode': '',
    'theme.lightId': 'muselo_white',
    'theme.darkId': 'muselo_dark',
    'theme.museloBrand': true,
    'theme.whiteDefault': true,
    'theme.hideBgDark': false,
    'theme.dynamicBg': false,
    'theme.fontShadow': false,
  };
  return s;
}
