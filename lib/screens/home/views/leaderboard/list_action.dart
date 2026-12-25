import '../../../../core/leaderboard.dart';
import '../../../../core/list.dart';
import '../../../../core/player/play_queue.dart';
import '../../../../core/sync_source_list.dart';
import '../../../../lang/i18n.dart';
import '../../../../models/types.dart';
import '../../../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../../../store/list/state.dart';
import '../../../../utils/tools.dart';

String _getListId(String id) => 'board__$id';

/// 播放某个榜单：正是当前已加载的榜单时直接用已加载的歌曲，否则由 handlePlay 自己拉取
/// （不能一律传入当前已加载的歌曲，否则从菜单播放别的榜单会放错歌）。
void playBoard(String id) {
  final info = leaderboardState.listDetailInfo;
  handlePlay(id, info.id == id ? info.list : null);
}

Future<void> handlePlay(
  String id, [
  List<Map<String, dynamic>>? list,
  int index = 0,
]) async {
  var isPlayingList = false;
  final listId = _getListId(id);
  if (list == null || list.isEmpty)
    list = asMapList((await getListDetail(id, 1))['list']);
  if (list.isNotEmpty) {
    await playWholeList([...list], index, key: listId);
    isPlayingList = true;
  }
  final fullList = await getListDetailAll(id);
  if (fullList.isEmpty) return;
  // 先用已加载的一页开始播放，整张取回后补全播放列表（期间换了别的列表就不动）。
  if (isPlayingList) {
    await completeWholeList(listId, [...fullList]);
  } else {
    await playWholeList([...fullList], index, key: listId);
  }
}

/// 已收藏为列表的榜单（按 sourceListId = board__id 认）
Map<String, dynamic>? findCollectedBoard(String id, [List<Map<String, dynamic>>? lists]) {
  final listId = _getListId(id);
  return (lists ?? listState.userList).where((l) => legacyJsonEqual(l['sourceListId'], listId)).firstOrNull;
}

Future<void> handleCollect(String id, String name, String source) async {
  final targetList = findCollectedBoard(id);
  final listId = _getListId(id);
  if (targetList != null) {
    final confirm = await confirmDialog(
      message: i18n.t('duplicate_list_tip', {'name': targetList['name']}),
      cancelButtonText: i18n.t('list_import_part_button_cancel'),
      confirmButtonText: i18n.t('list_sync'),
    );
    if (!confirm) return;
    syncSourceList(targetList);
    return;
  }
  final list = await getListDetailAll(id);
  await createList(
    name: name,
    id: '${source}_${toMD5(listId)}',
    list: list,
    source: source,
    sourceListId: listId,
  );
  toast(i18n.t('collect_success'));
}
