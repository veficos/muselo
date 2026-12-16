// ignore_for_file: non_constant_identifier_names
import '../config/global_data.dart';
import '../event/future_reaction.dart';
import '../store/user_api/index.dart';
import '../store/user_api/action.dart' as action;
import '../utils/data.dart' as data;
import '../utils/log.dart' as logger;
import '../utils/native_modules/user_api.dart' as native;

Future<void> setUserApi(String apiId) async {
  muselo.qualityList = {};
  setUserApiStatus(false, 'initing');

  final target = state.list.where((api) => api['id'] == apiId).firstOrNull;
  if (target == null) throw Exception('api not found');
  final script = await data.getUserApiScript(target['id'] as String);
  native.loadScript({...target, 'script': script});
}

void destroyUserApi() {
  native.destroy();
}

void setUserApiStatus(dynamic status, dynamic message) {
  action.setStatus(status, message);
}

void setUserApiList(List<Map<String, dynamic>> list) {
  action.setUserApiList(list);
}

/// 返回新源的信息（含 id），调用方可据此把它设为当前源。
Future<Map<String, dynamic>> importUserApi(String script) async {
  final info = await data.addUserApi(script);
  action.addUserApi(info);
  return info;
}

Future<void> removeUserApi(List<String> ids) =>
    eventFutureReaction(data.removeUserApi(ids), action.setUserApiList);

Future<void> setUserApiAllowShowUpdateAlert(String id, bool enable) async {
  await data.setUserApiAllowShowUpdateAlert(id, enable);
  action.setUserApiAllowShowUpdateAlert(id, enable);
}

class UserApiLog {
  const UserApiLog();
  void info([
    Object? a = logger.omittedLogArgument,
    Object? b = logger.omittedLogArgument,
    Object? c = logger.omittedLogArgument,
    Object? d = logger.omittedLogArgument,
  ]) {
    if (muselo.isEnableUserApiLog) logger.log.info(a, b, c, d);
  }

  void warn([
    Object? a = logger.omittedLogArgument,
    Object? b = logger.omittedLogArgument,
    Object? c = logger.omittedLogArgument,
    Object? d = logger.omittedLogArgument,
  ]) {
    if (muselo.isEnableUserApiLog) logger.log.warn(a, b, c, d);
  }

  void error([
    Object? a = logger.omittedLogArgument,
    Object? b = logger.omittedLogArgument,
    Object? c = logger.omittedLogArgument,
    Object? d = logger.omittedLogArgument,
  ]) {
    if (muselo.isEnableUserApiLog) logger.log.error(a, b, c, d);
  }
}

const log = UserApiLog();
