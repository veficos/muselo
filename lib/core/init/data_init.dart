import '../../utils/boot_log.dart';
import '../../utils/data.dart' show getViewPrevState;
import '../../utils/fs.dart';
import '../../utils/tools.dart';
import '../common.dart';
import '../dislike_list.dart';
import '../list.dart';

Future<void> dataInit(Map<String, dynamic> appSetting) async {
  bootLog('User list init...');
  setUserList(await getUserLists());
  setDislikeInfo(await getDislikeInfo());
  bootLog('User list inited.');
  setNavActiveId(((await getViewPrevState())['id'] ?? 'nav_songlist').toString());
  unlink(tempFilePath).catchError((_) {});
}
