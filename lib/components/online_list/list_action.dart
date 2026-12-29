import '../../navigation/navigation.dart' show pushCommentScreenFor;
import '../../core/dislike_list.dart';
import '../../core/share.dart';
import '../../core/player/player.dart';
import '../../core/player/play_queue.dart';
import '../../lang/i18n.dart';
import '../../store/player/state.dart';
import '../../utils/data.dart';
import '../../utils/log.dart';
import '../../utils/tools.dart';

// 在线列表菜单项背后的操作实现，供 [OnlineList] 及其他在线列表页面复用。

/// 立即播放单曲。
void handlePlay(Map<String, dynamic> musicInfo) => playSingle(musicInfo);

/// 稍后播放：有多选歌曲时全部加入并退出多选（调用 [onCancelSelect]），否则只加入 [musicInfo]。
void handlePlayLater(Map<String, dynamic> musicInfo, List<Map<String, dynamic>> selectedList, void Function() onCancelSelect) {
  if (selectedList.isNotEmpty) {
    playLater(selectedList);
    onCancelSelect();
  } else {
    playLater([musicInfo]);
  }
}

/// 分享歌曲。
void handleShare(Map<String, dynamic> musicInfo) {
  shareMusicInfo(musicInfo);
}

/// 列表菜单「歌曲评论」：直接打开这首歌的评论页。
void handleShowMusicComment(Map<String, dynamic> minfo) {
  pushCommentScreenFor(minfo);
}

/// 清除这首歌已缓存的播放地址，成功后提示。
Future<void> clearMusicUrl(Map<String, dynamic> musicInfo) async {
  try {
    await clearMusicUrlByMusic(musicInfo);
  } catch (error) {
    // 原始错误只写日志；界面用警告框说明未清理成功，重试代价很低。
    log.error('clear music url cache failed: $error');
    await showFailureAlert(i18n.t('list_remove_cache_fail_tip'), message: i18n.t('list_remove_cache_fail_reason'), onRetry: () => clearMusicUrl(musicInfo));
    return;
  }
  toast(i18n.t('list_remove_cache_success_tip'));
}

/// 确认后把歌曲（及歌手）加入「不喜欢」名单；若当前正在播放的歌因此被屏蔽，立即切到下一首。
Future<void> handleDislikeMusic(Map<String, dynamic> musicInfo) async {
  final singer = musicInfo['singer']?.toString() ?? '';
  final confirm = await confirmDialog(
    message: singer.isNotEmpty
        ? i18n.t('lists_dislike_music_singer_tip', {'name': musicInfo['name'], 'singer': singer})
        : i18n.t('lists_dislike_music_tip', {'name': musicInfo['name']}),
    cancelButtonText: i18n.t('cancel_button_text_2'),
    confirmButtonText: i18n.t('dislike'),
    bgClose: false,
    destructive: true,
  );
  if (!confirm) return;
  await addDislikeInfo([
    {'name': musicInfo['name'], 'singer': singer}
  ]);
  toast(i18n.t('lists_dislike_music_add_tip'));
  final cur = (playerState.playMusicInfo as Map)['musicInfo'];
  if (hasDislike(cur == null ? null : Map<String, dynamic>.from(cur as Map))) {
    playNext(true);
  }
}
