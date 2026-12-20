// ignore_for_file: non_constant_identifier_names
import '../config/global_data.dart';
import '../event/future_reaction.dart';
import '../store/user_api/index.dart';
import '../store/user_api/action.dart' as action;
import '../utils/data.dart' as data;
import '../utils/log.dart' as logger;
import '../utils/music_sdk/api_source.dart' show userApiKindOf;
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

final _audioChannels = <String, native.UserApiChannel>{};
final _audioUnwire = <String, void Function()>{};
final _audioPending = <String>{};
var _audioGeneration = 0;

/// 正在运行的音频源脚本 id（按源列表顺序）。
List<String> get runningAudioSourceIds => [..._audioChannels.keys];

/// 当前源列表里的音频源脚本。
List<Map<String, dynamic>> get audioSourceList => [for (final a in state.list) if (userApiKindOf(a) == 'audio') a];

/// 重新加载全部音频源脚本：每个脚本一个通道，同时运行，各自负责自己声明的平台
/// （例如 Bilibili 脚本负责 bi、听友FM 脚本负责 ty）；两个脚本声明同一平台时列表里靠前的优先。
/// 返回时脚本已开始加载；全部初始化完（成功或失败）时 [Muselo.audioApiInitPromise] 完成。
Future<void> reloadAudioSources() async {
  final generation = ++_audioGeneration;
  for (final id in [..._audioChannels.keys]) {
    _audioUnwire.remove(id)?.call();
    _audioChannels.remove(id)!.destroy();
  }
  _audioPending.clear();
  muselo.clearAudioScriptApis();
  action.clearAudioStatuses();
  muselo.resetApiInit('audio');

  final list = audioSourceList;
  muselo.audioScriptOrder = [for (final a in list) a['id'] as String];
  if (list.isEmpty) {
    muselo.resolveApiInit('audio', true);
    return;
  }
  _audioPending.addAll(muselo.audioScriptOrder);
  for (final info in list) {
    final id = info['id'] as String;
    setUserApiStatus(false, 'initing', 'audio', id);
    final channel = native.UserApiChannel();
    _audioChannels[id] = channel;
    _audioUnwire[id] = wireUserApiChannel(channel, 'audio', scriptId: id);
    try {
      final script = await data.getUserApiScript(id);
      if (generation != _audioGeneration) return;
      channel.loadScript({...info, 'script': script});
    } catch (e) {
      setUserApiStatus(false, e.toString(), 'audio', id);
      audioScriptSettled(id);
    }
  }
}

/// 音频源脚本 [id] 初始化完（成功或失败）；全部完成时放行等待音频源的取链。
void audioScriptSettled(String id) {
  if (!_audioPending.remove(id)) return;
  if (_audioPending.isEmpty) muselo.resolveApiInit('audio', true);
}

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

/// 源列表与正在运行的音频源不一致（导入、删除、仓库更新），或 [reload] 中有正在运行的脚本被更新时，重新加载音频源。
void syncAudioSources({Iterable<String> reload = const []}) {
  final wanted = [for (final a in audioSourceList) a['id'] as String];
  final running = runningAudioSourceIds;
  final changed = wanted.length != running.length || [for (var i = 0; i < wanted.length; i++) if (wanted[i] != running[i]) i].isNotEmpty;
  if (changed || reload.any(running.contains)) reloadAudioSources();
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
