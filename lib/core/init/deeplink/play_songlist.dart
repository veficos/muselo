import '../../../config/constant.dart';
import '../../../store/list/state.dart';
import '../../list.dart';
import '../../player/player.dart';
import '../../songlist.dart';
import 'utils.dart' show decodeLinkComponent;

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
    if (listState.tempListMeta['id'] == id) await setTempList(playListId, all);
  } else {
    await setTempList(playListId, all);
    await playList(ListIds.temp, getSonglistPlayIndex(all, playIndex));
  }
}

Future<void> playSonglist(String source, String? link, [num? playIndex]) async {
  try {
    await _playSongListDetail(source, link, playIndex);
  } catch (err) {
    // ignore: avoid_print
    print(err);
    throw Exception('Get play list failed.');
  }
}
