import '../../../config/constant.dart';
import '../../../store/list/state.dart';
import '../../list.dart';
import '../../player/player.dart';
import '../../songlist.dart';
import 'utils.dart' show decodeLinkComponent;

/// 把链接里从 1 开始的播放序号换算成列表下标，越界时夹到首尾；未给出时播第一首。
int getSonglistPlayIndex(List list, [num? index]) {
  if (index == null) {
    index = 1;
  } else {
    if (index < 1) {
      index = 1;
    } else if (index > list.length) {
      index = list.length;
    }
  }
  final position = index - 1;
  return position.isFinite && position == position.truncateToDouble()
      ? position.toInt()
      : -1;
}

/// 先取歌单第一页立即开始播放，再取完整歌单替换临时列表。
///
/// 指定的序号超出第一页时，等完整歌单取回后再播放。
Future<void> _playSongListDetail(String source, String? link, [num? playIndex]) async {
  if (link == null) return;
  var isPlayingList = false;
  final id = decodeLinkComponent(link);
  final playListId = '${source}__$id';
  final list = List<Map<String, dynamic>>.from(((await getListDetail(id, source, 1))['list'] as List?) ?? const []);
  if (playIndex == null || list.length > playIndex) {
    isPlayingList = true;
    await setTempList(playListId, list);
    await playList(ListIds.temp, getSonglistPlayIndex(list, playIndex));
  }
  final all = await getListDetailAll(source, id);
  if (isPlayingList) {
    // 期间用户可能已切到别的列表，只在临时列表仍是这个歌单时才替换
    if (listState.tempListMeta['id'] == id) await setTempList(playListId, all);
  } else {
    await setTempList(playListId, all);
    await playList(ListIds.temp, getSonglistPlayIndex(all, playIndex));
  }
}

/// 通过链接播放平台歌单；失败时抛出统一的 `Get play list failed.` 异常。
Future<void> playSonglist(String source, String? link, [num? playIndex]) async {
  try {
    await _playSongListDetail(source, link, playIndex);
  } catch (err) {
    // ignore: avoid_print
    print(err);
    throw Exception('Get play list failed.');
  }
}
