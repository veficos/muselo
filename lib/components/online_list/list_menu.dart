import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../utils/platform_features.dart' show isDesktopPlatform;

import '../../core/dislike_list.dart';
import '../../core/album.dart' show canOpenAlbum, openAlbumOf;
import '../../core/singer.dart' show canOpenSinger, openSingerOf;
import '../../screens/cloud_drive/actions.dart' show handleSongDownload, handleUploadSongs;
import '../../lang/i18n.dart';
import '../../utils/data.dart';
import '../ios/ios_pull_down_menu.dart';

/// 菜单操作的目标：[musicInfo] 为当前歌曲；[selectedList] 非空时表示批量操作。
class OnlineListSelectInfo {
  final Map<String, dynamic> musicInfo;
  final List<Map<String, dynamic>> selectedList;
  const OnlineListSelectInfo({required this.musicInfo, required this.selectedList});
}

typedef SelectInfoCallback = void Function(OnlineListSelectInfo info);

/// 在线列表单首歌的菜单（无界面的控制器）：轻点行尾「⋯」弹下拉菜单，长按歌曲弹带预览的上下文菜单，两者内容相同。
///
/// 分组：〔稍后播放、添加到、下载、上传〕〔分享、换源、歌手、专辑、评论〕〔选择、清理缓存〕〔不喜欢〕。
/// 当前歌曲做不了的操作直接隐藏（如本地歌曲没有下载 / 换源 / 评论）。轻点歌曲本身就是播放，菜单里不再重复「播放」。
class OnlineListMenu extends StatefulWidget {
  final SelectInfoCallback onPlayLater;
  final SelectInfoCallback onAdd;
  final SelectInfoCallback onToggleSource;
  final SelectInfoCallback onCopyName;
  final SelectInfoCallback onMusicSourceDetail;
  final SelectInfoCallback onRemoveCache;
  final SelectInfoCallback onDislikeMusic;

  /// 「选择」：以这首歌为第一首进入多选（仅移动端显示）。
  final SelectInfoCallback onSelect;
  const OnlineListMenu({
    super.key,
    required this.onPlayLater,
    required this.onAdd,
    required this.onToggleSource,
    required this.onCopyName,
    required this.onMusicSourceDetail,
    required this.onRemoveCache,
    required this.onDislikeMusic,
    required this.onSelect,
  });
  @override
  State<OnlineListMenu> createState() => OnlineListMenuState();
}

class OnlineListMenuState extends State<OnlineListMenu> {
  /// 菜单显示期间为 true，忽略重复的打开请求。
  bool _showing = false;

  /// 打开菜单。[anchor] 为触发控件（「⋯」或整行）的屏幕矩形；同时提供 [preview] 与 [anchor] 时以上下文菜单展示。
  Future<void> show(OnlineListSelectInfo selectInfo, {Rect? anchor, Widget? preview}) async {
    if (_showing || !mounted) return;
    _showing = true;
    try {
      final sections = await _sections(selectInfo.musicInfo);
      if (!mounted) return;
      final action = preview != null && anchor != null
          ? await showIosContextMenu<String>(context: context, sections: sections, anchor: anchor, preview: preview)
          : await showIosPullDownMenu<String>(context: context, sections: sections, anchor: anchor);
      if (!mounted || action == null) return;
      _handleMenuPress(selectInfo, action);
    } finally {
      _showing = false;
    }
  }

  /// 构建菜单分组。「清理缓存」只在存在缓存的播放地址时出现，因此弹出前先查询，最多等 300ms，超时视为没有缓存。
  Future<List<IosMenuSection<String>>> _sections(Map<String, dynamic> musicInfo) async {
    final isLocal = musicInfo['source'] == 'local';
    var hasCache = false;
    try {
      hasCache = await hasMusicUrlByMusic(musicInfo).timeout(const Duration(milliseconds: 300));
    } catch (_) {}
    return [
      IosMenuSection([
        IosMenuItem('playLater', i18n.t('play_later'), icon: CupertinoIcons.clock),
        IosMenuItem('add', i18n.t('add_to'), icon: CupertinoIcons.folder_badge_plus),
        if (!isLocal) IosMenuItem('download', i18n.t('cloud_download_song'), icon: CupertinoIcons.arrow_down_circle),
        IosMenuItem('upload', i18n.t('cloud_upload_song'), icon: CupertinoIcons.cloud_upload),
      ]),
      IosMenuSection([
        IosMenuItem('copyName', i18n.t('copy_name'), icon: CupertinoIcons.square_arrow_up),
        if (!isLocal) IosMenuItem('toggleSource', i18n.t('list_menu_toggle_source'), icon: CupertinoIcons.arrow_2_circlepath),
        if (canOpenSinger(musicInfo)) IosMenuItem('singer', i18n.t('singer_open'), icon: CupertinoIcons.person),
        if (canOpenAlbum(musicInfo)) IosMenuItem('album', i18n.t('album_open'), icon: CupertinoIcons.music_albums),
        if (!isLocal) IosMenuItem('musicSourceDetail', i18n.t('music_source_comment'), icon: CupertinoIcons.bubble_left),
      ]),
      IosMenuSection([
        // PC 使用 ⌘/Ctrl、Shift 单击高亮多选并右键批量操作，因此不提供勾选式的「选择」模式。
        if (!isDesktopPlatform) IosMenuItem('select', i18n.t('list_select'), icon: CupertinoIcons.checkmark_circle),
        if (hasCache) IosMenuItem('removeCache', i18n.t('list_remove_cache'), icon: CupertinoIcons.clear),
      ]),
      IosMenuSection([
        if (!hasDislike(musicInfo)) IosMenuItem('dislike', i18n.t('dislike'), icon: CupertinoIcons.hand_thumbsdown, destructive: true),
      ]),
    ];
  }

  void _handleMenuPress(OnlineListSelectInfo info, String action) {
    switch (action) {
      case 'playLater':
        widget.onPlayLater(info);
      case 'add':
        widget.onAdd(info);
      case 'download':
        handleSongDownload(info.musicInfo);
      case 'upload':
        // 在线 / 网盘歌曲会先下载到本机再上传。
        handleUploadSongs(context, [info.musicInfo]);
      case 'toggleSource':
        widget.onToggleSource(info);
      case 'copyName':
        widget.onCopyName(info);
      case 'singer':
        openSingerOf(context, info.musicInfo);
      case 'album':
        openAlbumOf(info.musicInfo);
      case 'musicSourceDetail':
        widget.onMusicSourceDetail(info);
      case 'select':
        widget.onSelect(info);
      case 'removeCache':
        widget.onRemoveCache(info);
      case 'dislike':
        widget.onDislikeMusic(info);
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
