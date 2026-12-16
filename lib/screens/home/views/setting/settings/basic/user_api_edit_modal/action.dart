import '../../../../../../../core/api_source.dart' show setApiSource;
import '../../../../../../../core/user_api.dart' show importUserApi;
import '../../../../../../../store/setting/state.dart';
import '../../../../../../../store/user_api/index.dart' as user_api;
import '../../../../../../../lang/i18n.dart';
import '../../../../../../../utils/fs.dart' show readFile;
import '../../../../../../../utils/log.dart' as logger;
import '../../../../../../../utils/tools.dart';

String _errMessage(Object error) {
  try {
    final dynamic e = error;
    final m = e.message;
    if (m is String) return m;
  } catch (_) {}
  return error.toString();
}

Future<bool> handleImportScript(String script) async {
  try {
    final info = await importUserApi(script);
    toast(i18n.t('user_api_import_success_tip'));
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
