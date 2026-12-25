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

/// 打开备份/列表文件（.json/.muselomc）：确认后导入列表。
Future<void> handleFileMuseloMcAction(FileType file) async {
  if (!await confirmDialog(message: i18n.t('deep_link_file_muselomc_confirm_tip', {'name': file.name}))) return;
  handleImportList(file.path);
}

/// 打开音频文件：读取元数据生成本地歌曲，加入「稍后播放」队首；正在播放时立即切到它。
Future<void> handleFileMusicAction(FileType file) async {
  final info = await readMetadata(file.path);
  final isPlaying = legacyTruthy(playerState.playMusicInfo['musicInfo']);
  final musicInfo = info != null ? buildLocalMusicInfo(file.path, info) : buildLocalMusicInfoByFilePath(file);
  addTempPlayList([
    {'listId': ListIds.playLater, 'musicInfo': musicInfo, 'isTop': true}
  ]);
  if (isPlaying) playNext();
}

/// 打开 .js 文件：确认后按音源脚本导入。
Future<void> handleFileJSAction(FileType file) async {
  if (!await confirmDialog(message: i18n.t('deep_link_file_js_confirm_tip', {'name': file.name}))) return;
  userApiImportKind = 'music';
  handleImportLocalFile(file.path);
}
