import 'dart:async';

import '../../../../../navigation/navigation.dart' show pushCommentScreenFor;
import '../../../../../core/dislike_list.dart';
import '../../../../../core/list.dart';
import '../../../../../core/share.dart';
import '../../../../../core/player/player.dart';
import '../../../../../core/player/play_queue.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../models/types.dart';
import '../../../../../store/player/state.dart';
import '../../../../../store/setting/state.dart';
import '../../../../../utils/data.dart' show clearMusicUrlByMusic;
import '../../../../../utils/index.dart';
import '../../../../../utils/list_manage.dart' show getListMusicSync;
import '../../../../../utils/log.dart';
import '../../../../../utils/tools.dart';
import '../../../../../config/legacy_values.dart' show legacyTruthy;
import '../../../../../utils/legacy_undefined.dart';
import '../../../../../utils/legacy_string.dart' show legacyString, legacyJsonEqual;

// 「我的列表」歌曲列表的操作集合：播放、移除、移动、编辑、搜索、换源等，供列表与菜单调用。
void handlePlay(dynamic listId, int index) => playMyList(listId, index);

/// 稍后播放：有多选时作用于全部选中项并退出多选，否则只作用于 [musicInfo]。
void handlePlayLater(dynamic listId, MusicInfo musicInfo, List<MusicInfo> selectedList, void Function() onCancelSelect) {
  if (selectedList.isNotEmpty) {
    playLater(selectedList);
    onCancelSelect();
  } else {
    playLater([musicInfo]);
  }
}

/// 移除歌曲：多选时弹确认后批量移除；单首走 [removeMusicWithUndo]。
void handleRemove(dynamic listId, MusicInfo musicInfo, List<MusicInfo> selectedList, void Function() onCancelSelect) {
  if (selectedList.isNotEmpty) {
    confirmDialog(message: i18n.t('list_remove_music_multi_tip', {'num': selectedList.length}), confirmButtonText: i18n.t('delete'), destructive: true).then((isRemove) {
      if (!isRemove) return;
      removeListMusics(listId, selectedList.map((s) => legacyProperty(s, 'id')).toList());
      onCancelSelect();
    });
  } else {
    unawaited(removeMusicWithUndo(listId, musicInfo));
  }
}

/// 移除单首歌（左滑或菜单「移除」）：不弹确认，移除后底部提示 5 秒，可「撤销」放回原位置。
Future<void> removeMusicWithUndo(dynamic listId, MusicInfo musicInfo) async {
  final id = legacyProperty(musicInfo, 'id');
  final index = (await getListMusics(listId)).indexWhere((m) => legacyJsonEqual(legacyProperty(m, 'id'), id));
  await removeListMusics(listId, [id]);
  toastWithAction(i18n.t('list_removed_tip', {'name': musicInfo.name}), i18n.t('undo'), () async {
    await addListMusics(listId, [musicInfo], 'bottom');
    if (index > -1) await updateListMusicPosition(listId, index, [id]);
  });
}

/// 把选中歌曲（无多选时为 [musicInfo]）移动到 [position]。
void handleUpdateMusicPosition(num position, dynamic listId, MusicInfo musicInfo, List<MusicInfo> selectedList, void Function() onCancelSelect) {
  if (selectedList.isNotEmpty) {
    updateListMusicPosition(listId, position, selectedList.map((s) => legacyProperty(s, 'id')).toList());
    onCancelSelect();
  } else {
    updateListMusicPosition(listId, position, [legacyProperty(musicInfo, 'id')]);
  }
}

/// 编辑歌曲信息；[newInfo] 包含 `name`、`singer`、`albumName`，专辑名写入 `meta`。
void handleUpdateMusicInfo(dynamic listId, MusicInfo musicInfo, Map<String, dynamic> newInfo) {
  updateListMusics([
    {
      'id': listId,
      'musicInfo': legacySongCopy(musicInfo, {
        'name': legacyProperty(newInfo, 'name'),
        'singer': legacyProperty(newInfo, 'singer'),
        'meta': legacySongCopy(legacyProperty(musicInfo, 'meta'), {
          'albumName': legacyProperty(newInfo, 'albumName'),
        }),
      }),
    }
  ]);
}

void handleShare(MusicInfo musicInfo) => shareMusicInfo(musicInfo);

dynamic _albumOf(MusicInfo m) =>
    legacyProperty(legacyProperty(m, 'meta'), 'albumName');

bool _contains(dynamic value, String text) =>
    !legacyNullish(value) && (value as String).toLowerCase().contains(text);

String _searchText(MusicInfo m) {
  final album = _albumOf(m);
  return '${legacyString(legacyProperty(m, 'name'))}'
      '${legacyString(legacyProperty(m, 'singer'))}'
      '${legacyTruthy(album) ? legacyString(album) : ''}';
}

/// 列表内搜索。
///
/// 排序：歌名包含 > 歌手包含 > 专辑包含 > 其余按字符顺序模糊匹配（`a.*b.*c`）并按相似度降序。
List<MusicInfo> searchListMusic(List<MusicInfo> list, String text) {
  final fullName = Set<MusicInfo>.identity();
  final fullSinger = Set<MusicInfo>.identity();
  final fullAlbum = Set<MusicInfo>.identity();
  final set = Set<MusicInfo>.identity();
  final textLower = text.toLowerCase();
  for (final m in list) {
    if (_contains(legacyProperty(m, 'name'), textLower)) {
      fullName.add(m);
      set.add(m);
    } else if (_contains(legacyProperty(m, 'singer'), textLower)) {
      fullSinger.add(m);
      set.add(m);
    } else if (_contains(_albumOf(m), textLower)) {
      fullAlbum.add(m);
      set.add(m);
    }
  }
  final rxp = RegExp('${text.split('').map(RegExp.escape).join('.*')}.*', caseSensitive: false);
  final result = <MusicInfo>[];
  for (final m in list) {
    if (set.contains(m)) continue;
    if (rxp.hasMatch(_searchText(m))) result.add(m);
  }
  final sortedList = <({num num, MusicInfo data})>[];
  for (final m in result) {
    sortInsert(sortedList, (num: similar(text, _searchText(m)), data: m));
  }
  return [...fullName, ...fullSinger, ...fullAlbum, ...sortedList.map((i) => i.data).toList().reversed];
}

/// 列表菜单「歌曲评论」：直接打开这首歌的评论页。
void handleShowMusicComment(Map<String, dynamic> minfo) {
  pushCommentScreenFor(minfo);
}

/// 清除这首歌缓存的播放地址，成功/失败都会给出提示。
Future<void> clearMusicUrl(MusicInfo musicInfo) async {
  try {
    await clearMusicUrlByMusic(musicInfo);
  } catch (error) {
    // 原始错误只写日志；弹窗只说明清理失败并提供重试（重试代价很低）
    log.error('clear music url cache failed: $error');
    await showFailureAlert(i18n.t('list_remove_cache_fail_tip'), message: i18n.t('list_remove_cache_fail_reason'), onRetry: () => clearMusicUrl(musicInfo));
    return;
  }
  toast(i18n.t('list_remove_cache_success_tip'));
}

/// 确认后把歌曲（含歌手）加入不喜欢列表；若当前播放的歌命中不喜欢规则则立即切下一首。
Future<void> handleDislikeMusic(MusicInfo musicInfo) async {
  final confirm = await confirmDialog(
    message: musicInfo.singer.isNotEmpty
        ? i18n.t('lists_dislike_music_singer_tip', {'name': musicInfo.name, 'singer': musicInfo.singer})
        : i18n.t('lists_dislike_music_tip', {'name': musicInfo.name}),
    cancelButtonText: i18n.t('cancel_button_text_2'),
    confirmButtonText: i18n.t('dislike'),
    bgClose: false,
    destructive: true,
  );
  if (!confirm) return;
  await addDislikeInfo([
    {'name': musicInfo.name, 'singer': musicInfo.singer}
  ]);
  toast(i18n.t('lists_dislike_music_add_tip'));
  if (hasDislike(playerState.playMusicInfoMusicInfo)) playNext(true);
}

/// 换源：用 [toggleMusicInfo] 替换列表中的 [musicInfo]，并保持原位置。
///
/// 原歌曲已不在列表时直接按设置位置添加；若新歌曲已存在于列表，先确认再一并移除旧条目。
/// 正在播放的就是被替换的歌时，切到新歌播放。返回 false 表示用户取消。
Future<bool> handleToggleSource(dynamic listId, MusicInfo musicInfo, MusicInfo toggleMusicInfo) async {
  final list = getListMusicSync(listId);
  final oldId = legacyProperty(musicInfo, 'id');
  var oldIdx = list.indexWhere((m) => legacyJsonEqual(legacyProperty(m, 'id'), oldId));
  if (oldIdx < 0) {
    addListMusics(listId, [toggleMusicInfo], settingState.setting['list.addMusicLocationType']);
    return true;
  }
  final id = toggleMusicInfo.id;
  final index = list.indexWhere((m) => legacyJsonEqual(legacyProperty(m, 'id'), id));
  final removeIds = [oldId];
  if (index > -1) {
    if (!await confirmDialog(
      message: i18n.t('music_toggle__duplicate_tip'),
      cancelButtonText: i18n.t('cancel'),
      confirmButtonText: i18n.t('dialog_confirm'),
    )) {
      return false;
    }
    removeIds.add(id);
  }
  removeListMusics(listId, removeIds).then((_) async {
    await addListMusics(listId, [toggleMusicInfo], 'bottom');
    if (index != -1 && index < oldIdx) oldIdx--;
    await updateListMusicPosition(listId, oldIdx, [id]);
    if (legacyJsonEqual(playerState.playMusicInfoListId, listId) && legacyJsonEqual(playerState.playMusicInfoMusicInfo == null ? legacyUndefined : legacyProperty(playerState.playMusicInfoMusicInfo, 'id'), oldId)) {
      playListById(listId, toggleMusicInfo.id);
    }
  });
  return true;
}
