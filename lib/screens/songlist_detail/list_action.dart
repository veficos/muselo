import '../../core/list.dart';
import '../../core/player/play_queue.dart';
import '../../core/songlist.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../store/list/state.dart';
import '../../utils/tools.dart';

String _getListId(String id, String source) => '${source}__$id';

/// 播放歌单：以 [list]（为空时先取第一页）立即从 [index] 开始播放，随后取回整张歌单补全播放列表。
/// 若第一页也没取到，则等整张取回后再开始播放。
Future<void> handlePlay(
  String id,
  String source, [
  List<Map<String, dynamic>>? list,
  int index = 0,
]) async {
  final listId = _getListId(id, source);
  var isPlayingList = false;
  if (list == null || list.isEmpty)
    list = asMapList((await getListDetail(id, source, 1))['list']);
  if (list.isNotEmpty) {
    await playWholeList([...list], index, key: listId);
    isPlayingList = true;
  }
  final fullList = await getListDetailAll(source, id);
  if (fullList.isEmpty) return;
  // 已用部分歌曲开始播放时只补全队列；补全期间若用户已换到别的列表，completeWholeList 不会改动。
  if (isPlayingList) {
    await completeWholeList(listId, [...fullList]);
  } else {
    await playWholeList([...fullList], index, key: listId);
  }
}

/// 查找该歌单收藏后生成的「我的列表」，未收藏返回 null；[lists] 默认取 listState.userList。
/// 当前收藏时列表 id 为 `source_MD5(source__id)`、sourceListId 为歌单原始 id；
/// 旧版本把 sourceListId 记为 `source__id`。三种形式都要能匹配。
Map<String, dynamic>? findCollectedList(String id, String source, [List<Map<String, dynamic>>? lists]) {
  final listId = _getListId(id, source);
  final localId = '${source}_${toMD5(listId)}';
  return (lists ?? listState.userList)
      .where((l) =>
          legacyJsonEqual(l['id'], localId) ||
          legacyJsonEqual(l['sourceListId'], listId) ||
          (legacyJsonEqual(l['sourceListId'], id) && legacyJsonEqual(l['source'], source)))
      .firstOrNull;
}

/// 收藏按钮的处理：未收藏时取回整张歌单创建为「我的列表」；已收藏时确认后取消收藏。
Future<void> handleCollect(String id, String source, String name) async {
  final targetList = findCollectedList(id, source);
  final listId = _getListId(id, source);
  // 已收藏时按钮即「取消收藏」：确认后删除收藏生成的列表。同步歌单新歌曲的入口在收藏页该列表的菜单里，不在这里。
  if (targetList != null) {
    final confirm = await confirmDialog(
      message: i18n.t('collect_songlist_cancel_tip', {'name': targetList['name']}),
      confirmButtonText: i18n.t('collect_songlist_cancel'),
      destructive: true,
    );
    if (!confirm) return;
    await removeUserList([targetList['id']]);
    toast(i18n.t('collect_songlist_cancel_success'));
    return;
  }
  final list = await getListDetailAll(source, id);
  await createList(
    name: name,
    id: '${source}_${toMD5(listId)}',
    list: list,
    source: source,
    sourceListId: id,
  );
  toast(i18n.t('collect_success'));
}
