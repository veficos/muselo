import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../core/album.dart' show canOpenAlbum, openAlbumOf;
import '../../../../../core/singer.dart' show canOpenSinger, openSingerOf;
import '../../../../../screens/cloud_drive/actions.dart' show handleSongDownload, handleUploadSongs;
import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../utils/platform_features.dart';
import '../../../../../core/dislike_list.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../models/types.dart';
import '../../../../../utils/data.dart';
import '../../../../../utils/fs.dart';

class MusicSelectInfo {
  final MusicInfo musicInfo;
  final List<MusicInfo> selectedList;
  final int index;
  final dynamic listId;
  const MusicSelectInfo({required this.musicInfo, required this.selectedList, required this.index, required this.listId});
}

/// 单首歌的菜单：轻点行尾「⋯」是下拉菜单，长按歌曲是带预览的上下文菜单，两者内容相同。
/// 分组：〔稍后播放、添加到、移动到〕〔下载、分享、换源、评论、编辑标签〕〔选择、调整位置、清理缓存〕〔不喜欢、移除〕；
/// 做不了的操作直接隐藏。轻点歌曲本身就是播放，菜单里不再重复「播放」。
class MusicListMenu extends StatefulWidget {
  final void Function(MusicSelectInfo) onPlayLater;
  final void Function(MusicSelectInfo) onAdd;
  final void Function(MusicSelectInfo) onMove;
  final void Function(MusicSelectInfo) onEditMetadata;
  final void Function(MusicSelectInfo) onCopyName;
  final void Function(MusicSelectInfo) onChangePosition;
  final void Function(MusicSelectInfo) onToggleSource;
  final void Function(MusicSelectInfo) onMusicSourceDetail;
  final void Function(MusicSelectInfo) onRemoveCache;
  final void Function(MusicSelectInfo) onDislikeMusic;
  final void Function(MusicSelectInfo) onRemove;

  /// 「选择」：以这首为第一首进入多选（与在线列表的歌曲菜单一致）；为 null 时不显示（PC 用 ⌘/Ctrl、Shift 多选）。
  final void Function(MusicSelectInfo)? onSelect;
  const MusicListMenu({
    super.key,
    required this.onPlayLater,
    required this.onAdd,
    required this.onMove,
    required this.onEditMetadata,
    required this.onCopyName,
    required this.onChangePosition,
    required this.onToggleSource,
    required this.onMusicSourceDetail,
    required this.onRemoveCache,
    required this.onDislikeMusic,
    required this.onRemove,
    this.onSelect,
  });
  @override
  State<MusicListMenu> createState() => MusicListMenuState();
}

class MusicListMenuState extends State<MusicListMenu> {
  bool _showing = false;

  /// [anchor] 为触发控件（「⋯」或整行）的屏幕矩形；给了 [preview] 时按上下文菜单展示。
  Future<void> show(MusicSelectInfo selectInfo, {Rect? anchor, Widget? preview}) async {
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

  /// 「编辑标签」要本地文件存在、「清理缓存」要有缓存的播放地址：先查好再弹出菜单（最多等 300ms，查不到就不显示这两项）。
  Future<List<IosMenuSection<String>>> _sections(MusicInfo musicInfo) async {
    final isLocal = musicInfo.source == 'local';
    final isCloud = musicInfo.source == 'cloud';
    var fileExists = false;
    var hasCache = false;
    try {
      final r = await Future.wait([
        isLocal && supportsTagWrite ? existsFile(musicInfo.meta['filePath']?.toString() ?? '') : Future.value(false),
        hasMusicUrlByMusic(musicInfo),
      ]).timeout(const Duration(milliseconds: 300));
      fileExists = r[0];
      hasCache = r[1];
    } catch (_) {}
    return [
      IosMenuSection([
        IosMenuItem('playLater', i18n.t('play_later'), icon: CupertinoIcons.clock),
        IosMenuItem('add', i18n.t('add_to'), icon: CupertinoIcons.folder_badge_plus),
        IosMenuItem('move', i18n.t('move_to'), icon: CupertinoIcons.folder),
      ]),
      IosMenuSection([
        if (!isLocal) IosMenuItem('download', i18n.t('cloud_download_song'), icon: CupertinoIcons.arrow_down_circle),
        IosMenuItem('upload', i18n.t('cloud_upload_song'), icon: CupertinoIcons.cloud_upload),
        IosMenuItem('copyName', i18n.t('copy_name'), icon: CupertinoIcons.square_arrow_up),
        IosMenuItem('toggleSource', i18n.t('list_menu_toggle_source'), icon: CupertinoIcons.arrow_2_circlepath),
        if (canOpenSinger(musicInfo)) IosMenuItem('singer', i18n.t('singer_open'), icon: CupertinoIcons.person),
        if (canOpenAlbum(musicInfo)) IosMenuItem('album', i18n.t('album_open'), icon: CupertinoIcons.music_albums),
        if (!isLocal && !isCloud) IosMenuItem('musicSourceDetail', i18n.t('music_source_comment'), icon: CupertinoIcons.bubble_left),
        if (fileExists) IosMenuItem('editMetadata', i18n.t('edit_metadata'), icon: CupertinoIcons.pencil),
      ]),
      IosMenuSection([
        if (widget.onSelect != null) IosMenuItem('select', i18n.t('list_select'), icon: CupertinoIcons.checkmark_circle),
        IosMenuItem('changePosition', i18n.t('change_position'), icon: CupertinoIcons.arrow_up_arrow_down),
        if (hasCache) IosMenuItem('removeCache', i18n.t('list_remove_cache'), icon: CupertinoIcons.clear),
      ]),
      IosMenuSection([
        if (!hasDislike(musicInfo)) IosMenuItem('dislike', i18n.t('dislike'), icon: CupertinoIcons.hand_thumbsdown, destructive: true),
        IosMenuItem('remove', i18n.t('delete'), icon: CupertinoIcons.minus_circle, destructive: true),
      ]),
    ];
  }

  void _handleMenuPress(MusicSelectInfo s, String action) {
    switch (action) {
      case 'playLater':
        widget.onPlayLater(s);
      case 'add':
        widget.onAdd(s);
      case 'move':
        widget.onMove(s);
      case 'editMetadata':
        widget.onEditMetadata(s);
      case 'download':
        handleSongDownload(s.musicInfo);
      case 'upload':
        // 在线 / 网盘歌曲先下载到本机再上传
        handleUploadSongs(context, [s.musicInfo]);
      case 'copyName':
        widget.onCopyName(s);
      case 'changePosition':
        widget.onChangePosition(s);
      case 'toggleSource':
        widget.onToggleSource(s);
      case 'singer':
        openSingerOf(context, s.musicInfo);
      case 'album':
        openAlbumOf(s.musicInfo);
      case 'musicSourceDetail':
        widget.onMusicSourceDetail(s);
      case 'removeCache':
        widget.onRemoveCache(s);
      case 'dislike':
        widget.onDislikeMusic(s);
      case 'remove':
        widget.onRemove(s);
      case 'select':
        widget.onSelect?.call(s);
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
