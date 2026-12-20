import '../../../config/constant.dart';
import '../../../config/legacy_values.dart';
import '../../../lang/i18n.dart';
import '../../../screens/home/views/mylist/my_list/list_action.dart' show buildLocalMusicInfo, buildLocalMusicInfoByFilePath;
import '../../../screens/home/views/setting/settings/backup/actions.dart' show handleImportList;
import '../../../screens/home/views/setting/settings/basic/user_api_edit_modal/action.dart' show handleImportLocalFile, userApiImportKind;
import '../../../store/player/state.dart';
import '../../../utils/fs.dart';
import '../../../utils/local_media_metadata.dart';
import '../../../utils/tools.dart';
import '../../player/player.dart';
import '../../player/temp_play_list.dart';

Future<void> handleFileMuseloMcAction(FileType file) async {
  if (!await confirmDialog(message: i18n.t('deep_link_file_muselomc_confirm_tip', {'name': file.name}))) return;
  handleImportList(file.path);
}

Future<void> handleFileMusicAction(FileType file) async {
  final info = await readMetadata(file.path);
  final isPlaying = legacyTruthy(playerState.playMusicInfo['musicInfo']);
  final musicInfo = info != null ? buildLocalMusicInfo(file.path, info) : buildLocalMusicInfoByFilePath(file);
  addTempPlayList([
    {'listId': ListIds.playLater, 'musicInfo': musicInfo, 'isTop': true}
  ]);
  if (isPlaying) playNext();
}

Future<void> handleFileJSAction(FileType file) async {
  if (!await confirmDialog(message: i18n.t('deep_link_file_js_confirm_tip', {'name': file.name}))) return;
  userApiImportKind = 'music';
  handleImportLocalFile(file.path);
}
