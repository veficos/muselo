import '../../../../../../../core/api_source.dart' show setApiSource;
import '../../../../../../../core/user_api.dart' show importUserApi, reloadAudioSources, reloadPlatformSources;
import '../../../../../../../store/setting/state.dart';
import '../../../../../../../store/user_api/index.dart' as user_api;
import '../../../../../../../lang/i18n.dart';
import '../../../../../../../utils/fs.dart' show readFile;
import '../../../../../../../utils/log.dart' as logger;
import '../../../../../../../utils/music_sdk/api_source.dart' show userApiKindOf;
import '../../../../../../../utils/tools.dart';

String _errMessage(Object error) {
  try {
    final dynamic e = error;
    final m = e.message;
    if (m is String) return m;
  } catch (_) {}
  return error.toString();
}

/// 导入页的来源：音乐源页面为 `music`，音频源页面为 `audio`，平台源页面为 `platform`（脚本头未声明种类时按它归类）。
String userApiImportKind = 'music';

Future<bool> handleImportScript(String script) async {
  try {
    final info = await importUserApi(script, kind: userApiImportKind);
    toast(i18n.t('user_api_import_success_tip'));
    // 音频源、平台源脚本导入后与同类源一起运行；音乐源在还没有可用的源时直接启用。
    switch (userApiKindOf(info)) {
      case 'audio':
        reloadAudioSources();
        return true;
      case 'platform':
        reloadPlatformSources();
        return true;
    }
    final active = settingState.setting['common.apiSource'];
    final id = info['id'];
    if (id is String && !user_api.state.list.any((a) => a['id'] == active && a['id'] != id)) setApiSource(id);
    return true;
  } catch (error, stack) {
    logger.log.error('$error\n$stack');
    toast(i18n.t('user_api_import_failed_tip', {'message': _errMessage(error)}), 'long');
    return false;
  }
}

/// 读取并导入本地脚本文件；导入成功返回 true（导入页据此自动返回）。
Future<bool> handleImportLocalFile(String path) async {
  final String script;
  try {
    script = await readFile(path);
  } catch (error) {
    toast(i18n.t('user_api_import_failed_tip', {'message': _errMessage(error)}), 'long');
    return false;
  }
  return handleImportScript(script);
}
