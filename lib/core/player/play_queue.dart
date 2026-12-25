import 'dart:async';

import '../../config/constant.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../store/player/state.dart';
import '../../store/setting/state.dart';
import '../../utils/list_manage.dart' show getListMusicSync, getListMusics;
import '../../utils/tools.dart' show toastWithAction;
import '../list.dart';
import 'played_list.dart' show clearPlayedList;
import 'player.dart';
import 'temp_play_list.dart';

// 「播放列表」（默认列表）就是播放队列：
// - 在歌单、榜单、我的列表、本地音乐等任意列表里点一首歌：用整个列表替换播放列表，从这首开始播放；
// - 单曲播放、搜索结果里播放：只把这首加进播放列表并播放；
// - 稍后播放：把这首插到播放列表里当前歌曲的后面。

/// 当前播放列表来自哪个来源列表（[playWholeList] 的 key）；异步取回整张歌单后据此判断是否还该补全。
String? _replacedBy;

String _idOf(Map<String, dynamic> m) => m['id']?.toString() ?? '';

/// 按 id 去重，保留首次出现的。
List<MusicInfo> _dedupe(List<MusicInfo> list) {
  final seen = <String>{};
  return [
    for (final m in list)
      if (seen.add(_idOf(m))) m,
  ];
}

/// 用 [list] 替换播放列表并播放第 [index] 首。[key] 标识来源列表，配合 [completeWholeList] 使用。
///
/// 列表与当前播放列表完全相同时原地播放；真正替换时清空已播放列表，并弹出可撤销的提示。
Future<void> playWholeList(List<MusicInfo> list, int index, {String? key}) async {
  if (list.isEmpty || index < 0 || index >= list.length) return;
  final target = _idOf(list[index]);
  _replacedBy = key;
  // 在播放列表本身里点歌：原地播放，不重写列表
  final current = getListMusicSync(ListIds.defaultList);
  final same = current.length == list.length && [for (var i = 0; i < list.length; i++) _idOf(current[i]) == _idOf(list[i])].every((b) => b);
  final previous = [...current];
  final previousPlaying = playerState.playerListId == ListIds.defaultList ? playerState.playMusicInfoMusicInfo : null;
  if (!same) {
    await overwriteListMusics(ListIds.defaultList, _dedupe(list));
    clearPlayedList();
  }
  clearTempPlayeList();
  final i = getListMusicSync(ListIds.defaultList).indexWhere((m) => _idOf(m) == target);
  if (i >= 0) await playList(ListIds.defaultList, i);
  // 被替换掉的播放列表可能是精心排过的几百首，点一下就没了，所以提示并允许「撤销」换回原来的列表
  if (!same && previous.isNotEmpty) {
    toastWithAction(i18n.t('play_queue_replaced_tip'), i18n.t('undo'), () => unawaited(_restore(previous, previousPlaying)));
  }
}

/// 撤销整单替换：放回原来的播放列表；原来正在播放的歌还在其中时接着播它。
Future<void> _restore(List<MusicInfo> previous, Map<String, dynamic>? playing) async {
  _replacedBy = null;
  await overwriteListMusics(ListIds.defaultList, previous);
  clearPlayedList();
  final id = playing == null ? null : _idOf(playing);
  final i = id == null ? -1 : previous.indexWhere((m) => _idOf(m) == id);
  if (i >= 0) await playList(ListIds.defaultList, i);
}

/// 歌单的完整歌曲异步取回后补全播放列表；期间播放列表已被别的来源替换时不动。
Future<void> completeWholeList(String key, List<MusicInfo> full) async {
  if (_replacedBy != key || full.isEmpty) return;
  await overwriteListMusics(ListIds.defaultList, _dedupe(full));
}

/// 单曲播放：只把这首加进播放列表（位置按「添加歌曲到列表时的位置」设置）并播放。
Future<void> playSingle(MusicInfo musicInfo) async {
  _replacedBy = null;
  await addListMusics(ListIds.defaultList, [musicInfo], settingState.setting['list.addMusicLocationType']);
  final index = getListMusicSync(ListIds.defaultList).indexWhere((m) => _idOf(m) == _idOf(musicInfo));
  if (index >= 0) await playList(ListIds.defaultList, index);
}

/// 稍后播放：把歌曲插到播放列表里当前歌曲后面（已在列表里的移过去）；没有在播放时直接开始播放第一首。
///
/// 当前不是在播放列表里播放（如外部链接打开的临时歌单）时，改放进「稍后播放」临时队列。
Future<void> playLater(List<MusicInfo> musicInfos) async {
  if (musicInfos.isEmpty) return;
  final playing = playerState.playMusicInfoMusicInfo;
  if (playing == null) {
    await playSingle(musicInfos.first);
    if (musicInfos.length > 1) await playLater(musicInfos.sublist(1));
    return;
  }
  if (playerState.playerListId != ListIds.defaultList || playerState.playMusicInfo['isTempPlay'] == true) {
    addTempPlayList([for (final m in musicInfos) {'listId': '', 'musicInfo': m}]);
    return;
  }
  final songs = _dedupe(musicInfos).where((m) => _idOf(m) != _idOf(playing)).toList();
  if (songs.isEmpty) return;
  await addListMusics(ListIds.defaultList, songs, 'bottom');
  final ids = songs.map(_idOf).toSet();
  final rest = getListMusicSync(ListIds.defaultList).where((m) => !ids.contains(_idOf(m))).toList();
  final position = rest.indexWhere((m) => _idOf(m) == _idOf(playing)) + 1;
  await updateListMusicPosition(ListIds.defaultList, position, songs.map((m) => m['id']).toList());
}

/// 在「我的列表」里播放第 [index] 首：播放列表本身原地播放，其它列表整个替换播放列表。
Future<void> playMyList(dynamic listId, int index) async {
  if (listId == ListIds.defaultList) {
    await playList(ListIds.defaultList, index);
    return;
  }
  await playWholeList(await getListMusics(listId), index, key: 'list__$listId');
}
