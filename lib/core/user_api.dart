// ignore_for_file: non_constant_identifier_names
import '../config/global_data.dart';
import '../event/future_reaction.dart';
import '../store/user_api/index.dart';
import '../store/user_api/action.dart' as action;
import '../utils/data.dart' as data;
import '../utils/log.dart' as logger;
import '../utils/music_sdk/api_source.dart' show multiScriptKinds, userApiKindOf;
import '../utils/native_modules/user_api.dart' as native;
import 'init/user_api/index.dart' show wireUserApiChannel;

/// 在音乐源通道里加载源 [apiId] 的脚本。
Future<void> setUserApi(String apiId) async {
  muselo.setKindApis('music', {}, {});
  setUserApiStatus(false, 'initing');

  final target = state.list.where((api) => api['id'] == apiId).firstOrNull;
  if (target == null) throw Exception('api not found');
  final script = await data.getUserApiScript(target['id'] as String);
  native.musicUserApiChannel.loadScript({...target, 'script': script});
}

void destroyUserApi() {
  native.musicUserApiChannel.destroy();
  muselo.setKindApis('music', {}, {});
}

/// 同时运行全部脚本的一类源（音频源、平台源）：每个脚本一个通道，各自负责自己声明的平台；
/// 两个脚本声明同一平台时源列表里靠前的优先。
class ScriptGroup {
  final String kind;
  ScriptGroup(this.kind);

  final _channels = <String, native.UserApiChannel>{};
  final _unwire = <String, void Function()>{};
  final _pending = <String>{};
  var _generation = 0;

  /// 正在运行的脚本 id（按源列表顺序）。
  List<String> get runningIds => [..._channels.keys];

  /// 当前源列表里这一类的脚本。
  List<Map<String, dynamic>> get list => [for (final a in state.list) if (userApiKindOf(a) == kind) a];

  /// 重新加载这一类的全部脚本。返回时脚本已开始加载；全部初始化完（成功或失败）时
  /// `muselo.apiInitFuture(kind)` 完成。
  Future<void> reload() async {
    final generation = ++_generation;
    for (final id in [..._channels.keys]) {
      _unwire.remove(id)?.call();
      _channels.remove(id)!.destroy();
    }
    _pending.clear();
    muselo.clearScriptApis(kind);
    action.clearScriptStatuses(kind);
    muselo.resetApiInit(kind);

    final scripts = list;
    muselo.scriptOrder[kind] = [for (final a in scripts) a['id'] as String];
    if (scripts.isEmpty) {
      muselo.resolveApiInit(kind, true);
      return;
    }
    _pending.addAll(muselo.scriptOrder[kind]!);
    for (final info in scripts) {
      final id = info['id'] as String;
      setUserApiStatus(false, 'initing', kind, id);
      final channel = native.UserApiChannel();
      _channels[id] = channel;
      _unwire[id] = wireUserApiChannel(channel, kind, scriptId: id);
      try {
        final script = await data.getUserApiScript(id);
        if (generation != _generation) return;
        channel.loadScript({...info, 'script': script});
      } catch (e) {
        setUserApiStatus(false, e.toString(), kind, id);
        settled(id);
      }
    }
  }

  /// 脚本 [id] 初始化完（成功或失败）；全部完成时放行等待这类源的请求。
  void settled(String id) {
    if (!_pending.remove(id)) return;
    if (_pending.isEmpty) muselo.resolveApiInit(kind, true);
  }

  /// 源列表与正在运行的脚本不一致（导入、删除、仓库更新），或 [reload] 中有正在运行的脚本被更新时，重新加载。
  void sync({Iterable<String> reload = const []}) {
    final wanted = [for (final a in list) a['id'] as String];
    final running = runningIds;
    final changed = wanted.length != running.length || [for (var i = 0; i < wanted.length; i++) if (wanted[i] != running[i]) i].isNotEmpty;
    if (changed || reload.any(running.contains)) this.reload();
  }
}

final scriptGroups = {for (final kind in multiScriptKinds) kind: ScriptGroup(kind)};

/// 当前源列表里的音频源脚本。
List<Map<String, dynamic>> get audioSourceList => scriptGroups['audio']!.list;

/// 当前源列表里的平台源脚本。
List<Map<String, dynamic>> get platformSourceList => scriptGroups['platform']!.list;

/// 重新加载全部音频源脚本（Bilibili 脚本负责 bi、听友FM 脚本负责 ty）。
Future<void> reloadAudioSources() => scriptGroups['audio']!.reload();

/// 重新加载全部平台源脚本。
Future<void> reloadPlatformSources() => scriptGroups['platform']!.reload();

/// [kind] 类脚本 [id] 初始化完（成功或失败）。
void scriptSettled(String kind, String id) => scriptGroups[kind]?.settled(id);

/// 没有声明 `@type audio` 的旧脚本被选成音乐源、初始化后只声明了音频源平台（Bilibili、听友FM）：
/// 改为音频源，音乐源换成第一个音乐源脚本，并重新加载音频源。
Future<void> reclassifyAsAudioSource(String id) async {
  await data.setUserApiType(id, 'audio');
  action.setUserApiList(data.currentUserApiList());
  final music = state.list.where((a) => userApiKindOf(a) == 'music').firstOrNull?['id']?.toString() ?? '';
  _onReclassified?.call(music);
  await reloadAudioSources();
}

/// 由 api_source.dart 注入：切换音乐源（避免循环依赖初始化顺序问题）。
void Function(String musicId)? _onReclassified;
set onAudioReclassified(void Function(String musicId) fn) => _onReclassified = fn;

/// 源列表与正在运行的音频源、平台源不一致时重新加载；[reload] 中正在运行的脚本即使仍在使用也重新加载。
void syncScriptSources({Iterable<String> reload = const []}) {
  for (final group in scriptGroups.values) {
    group.sync(reload: reload);
  }
}

void setUserApiStatus(dynamic status, dynamic message, [String kind = 'music', String? id]) {
  action.setStatus(status, message, kind, id);
}

void setUserApiList(List<Map<String, dynamic>> list) {
  action.setUserApiList(list);
}

/// 返回新源的信息（含 id），调用方可据此把它设为当前源。
/// [kind] 是导入入口所在的种类；脚本头 `@type` 已声明时以脚本为准。
Future<Map<String, dynamic>> importUserApi(String script, {String? kind}) async {
  final info = await data.addUserApi(script, null, kind);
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
