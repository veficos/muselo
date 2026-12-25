import '../../config/constant.dart';
import '../../store/dislike_list/state.dart' as dislike_state;
import '../../utils/dislike_manage.dart' show DislikeInfo, normalizeDislikeName;
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_array.dart';
import '../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../utils/legacy_undefined.dart';
import 'played_list.dart';

/// 规范化歌名/歌手名用于不喜欢规则匹配；非字符串时抛与 JS 相同的错误。
String _fixName(dynamic s) {
  if (legacyNullish(s)) return '';
  if (s is! String) throw ArgumentError('Name has no replaceAll method');
  return normalizeDislikeName(s);
}

typedef FilterMusicListResult = ({
  List<Map<String, dynamic>> filteredList,
  List<Map<String, dynamic>> canPlayList,
  int playerIndex,
});

/// 计算切歌候选列表（同步、纯函数）。
///
/// - canPlayList：可播放的歌曲（排除未下载完成的下载项与命中不喜欢规则的歌曲；当前播放的那首即使被不喜欢
///   也暂时保留，用于定位）；
/// - filteredList：canPlayList 再去掉本列表已播放过的歌曲；
/// - playerIndex：当前歌曲在结果列表中的位置，计算下一首/上一首以它为基准；当前歌曲被不喜欢时，会从列表里移除
///   并把 playerIndex 调整到它前面的位置。
FilterMusicListResult filterMusicList({
  required List<Map<String, dynamic>> playedList,
  required dynamic listId,
  required List<Map<String, dynamic>> list,
  Map<String, dynamic>? playerMusicInfo,
  required DislikeInfo dislikeInfo,
  required bool isNext,
}) {
  var playerIndex = -1;

  final canPlayList = <Map<String, dynamic>>[];
  final filteredPlayedList = playedList
      .where(
        (p) =>
            legacyJsonEqual(legacyProperty(p, 'listId'), listId) &&
            !legacyTruthy(legacyProperty(p, 'isTempPlay')),
      )
      .map((p) => p['musicInfo'] as Map<String, dynamic>)
      .toList();
  bool hasDislike(Map<String, dynamic> info) {
    final name = _fixName(info['name']);
    final singer = _fixName(info['singer']);
    return dislikeInfo.musicNames.contains(name) ||
        dislikeInfo.singerNames.contains(singer) ||
        dislikeInfo.names.contains('$name${SplitChar.dislikeName}$singer');
  }

  var isDislike = false;
  final filteredList = list.where((s) {
    if (s.containsKey('progress')) {
      if (!legacyTruthy(legacyProperty(s, 'isComplate'))) return false;
    } else if (hasDislike(s)) {
      if (!legacyJsonEqual(
        legacyProperty(s, 'id'),
        playerMusicInfo == null
            ? legacyUndefined
            : legacyProperty(playerMusicInfo, 'id'),
      )) {
        return false;
      }
      isDislike = true;
    }
    canPlayList.add(s);

    final index = filteredPlayedList.indexWhere(
      (m) => legacyJsonEqual(legacyProperty(m, 'id'), legacyProperty(s, 'id')),
    );
    if (index > -1) {
      filteredPlayedList.removeAt(index);
      return false;
    }
    return true;
  }).toList();

  if (playerMusicInfo != null) {
    if (isDislike) {
      if (filteredList.length <= 1) {
        if (filteredList.isNotEmpty) filteredList.removeAt(0);
        if (canPlayList.length > 1) {
          final currentMusicIndex = canPlayList.indexWhere(
            (m) => legacyJsonEqual(
              legacyProperty(m, 'id'),
              legacyProperty(playerMusicInfo, 'id'),
            ),
          );
          if (isNext) {
            playerIndex = currentMusicIndex - 1;
            if (playerIndex < 0 && canPlayList.length > 1) {
              playerIndex = canPlayList.length - 2;
            }
          } else {
            playerIndex = currentMusicIndex;
            if (canPlayList.length <= 1) playerIndex = -1;
          }
          legacyRemoveAt(canPlayList, currentMusicIndex);
        } else if (canPlayList.isNotEmpty) {
          canPlayList.removeAt(0);
        }
      } else {
        final currentMusicIndex = filteredList.indexWhere(
          (m) => legacyJsonEqual(
            legacyProperty(m, 'id'),
            legacyProperty(playerMusicInfo, 'id'),
          ),
        );
        if (isNext) {
          playerIndex = currentMusicIndex - 1;
          if (playerIndex < 0 && filteredList.length > 1) {
            playerIndex = filteredList.length - 2;
          }
        } else {
          playerIndex = currentMusicIndex;
          if (filteredList.length <= 1) playerIndex = -1;
        }
        legacyRemoveAt(filteredList, currentMusicIndex);
      }
    } else {
      playerIndex = (filteredList.isNotEmpty ? filteredList : canPlayList)
          .indexWhere(
            (m) => legacyJsonEqual(
              legacyProperty(m, 'id'),
              legacyProperty(playerMusicInfo, 'id'),
            ),
          );
    }
  }
  return (
    filteredList: filteredList,
    canPlayList: canPlayList,
    playerIndex: playerIndex,
  );
}

typedef FilterListResult = ({
  List<Map<String, dynamic>> filteredList,
  int playerIndex,
});

/// 计算切歌候选列表（见 [filterMusicList]），不喜欢规则取自当前 store。
///
/// 未播放的歌曲已全部播完时清空已播放列表，改用全部可播放歌曲，开始新一轮。
Future<FilterListResult> filterList({
  required List<Map<String, dynamic>> playedList,
  required dynamic listId,
  required List<Map<String, dynamic>> list,
  Map<String, dynamic>? playerMusicInfo,
  required bool isNext,
}) async {
  final r = filterMusicList(
    listId: listId,
    list: list,
    playedList: playedList,
    playerMusicInfo: playerMusicInfo,
    dislikeInfo: dislike_state.state.dislikeInfo,
    isNext: isNext,
  );
  if (r.filteredList.isEmpty && playedList.isNotEmpty) {
    clearPlayedList();
    return (filteredList: r.canPlayList, playerIndex: r.playerIndex);
  }
  return (filteredList: r.filteredList, playerIndex: r.playerIndex);
}
