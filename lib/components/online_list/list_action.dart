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

void handlePlay(Map<String, dynamic> musicInfo) => playSingle(musicInfo);

void handlePlayLater(Map<String, dynamic> musicInfo, List<Map<String, dynamic>> selectedList, void Function() onCancelSelect) {
  if (selectedList.isNotEmpty) {
    playLater(selectedList);
    onCancelSelect();
  } else {
    playLater([musicInfo]);
  }
}

void handleShare(Map<String, dynamic> musicInfo) {
  shareMusicInfo(musicInfo);
}

/// Muselo：列表菜单「歌曲评论」——直接打开这首歌的评论页。
void handleShowMusicComment(Map<String, dynamic> minfo) {
  pushCommentScreenFor(minfo);
}

Future<void> clearMusicUrl(Map<String, dynamic> musicInfo) async {
  try {
    await clearMusicUrlByMusic(musicInfo);
  } catch (error) {
    // 原始错误只写日志；警告框说明没清理成功，重试代价很低
    log.error('clear music url cache failed: $error');
    await showFailureAlert(i18n.t('list_remove_cache_fail_tip'), message: i18n.t('list_remove_cache_fail_reason'), onRetry: () => clearMusicUrl(musicInfo));
    return;
  }
  toast(i18n.t('list_remove_cache_success_tip'));
}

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
