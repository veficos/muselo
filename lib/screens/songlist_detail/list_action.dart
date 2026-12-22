import '../../config/constant.dart';
import '../../core/list.dart';
import '../../core/player/player.dart';
import '../../core/songlist.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../store/list/state.dart';
import '../../utils/tools.dart';

String _getListId(String id, String source) => '${source}__$id';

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
    await setTempList(listId, [...list]);
    playList(ListIds.temp, index);
    isPlayingList = true;
  }
  final fullList = await getListDetailAll(source, id);
  if (fullList.isEmpty) return;
  if (isPlayingList) {
    if (legacyJsonEqual(listState.tempListMeta['id'], listId))
      await setTempList(listId, [...fullList]);
  } else {
    await setTempList(listId, [...fullList]);
    playList(ListIds.temp, index);
  }
}

/// 已收藏为「我的列表」的那个用户列表；没收藏返回 null。
/// 收藏时列表 id 是 source_MD5(source__id)、sourceListId 是歌单原始 id；旧版本按
/// source__id 记录 sourceListId，这里三种都认。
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

Future<void> handleCollect(String id, String source, String name) async {
  final targetList = findCollectedList(id, source);
  final listId = _getListId(id, source);
  // 已收藏时这个按钮就是「取消收藏」：确认后删掉收藏生成的那个「我的列表」（更新歌曲在收藏页列表的菜单里）。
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
