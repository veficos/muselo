import '../../../utils/native_modules/background_timer.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';
import 'package:flutter/services.dart' show PlatformException;

import '../../../config/global_data.dart';
import '../../../config/legacy_values.dart' show legacyTruthy, legacyNumberString;
import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_error.dart';
import '../../../utils/log.dart' as app_log;
import '../../../utils/legacy_object_property.dart';
import '../../../event/state_event.dart';
import '../../../lang/i18n.dart';
import '../../../store/setting/state.dart';
import '../../../utils/data.dart' show getUserApiList;
import '../../../utils/music_sdk/api_source.dart' show SourceApi, userApiKindOfSource;
import '../../../utils/music_sdk/base.dart' show CancelableResult;
import '../../../utils/music_sdk/platform_def.dart';
import '../../../utils/native_modules/user_api.dart' show UserApiChannel, musicUserApiChannel;
import '../../../utils/tools.dart' show confirmDialog, openUrl, tipDialog;
import '../../user_api.dart' show log, scriptSettled, reclassifyAsAudioSource, setUserApiList, setUserApiStatus;
import 'request.dart';
import 'script_fetch.dart' show ScriptFetchError;

// 宿主一侧的脚本通道桥接：把 QuickJS 里运行的音乐源/音频源/平台源脚本接成 SourceApi / PlatformDef，
// 并代脚本发出网络请求。

/// 一个等待脚本响应的请求及其超时定时器。
class _PendingRequest {
  final Completer<dynamic> completer;
  final Timer timeout;
  _PendingRequest(this.completer, this.timeout);
}

final _random = Random();

/// 生成请求键：沿用原版 JS 的写法（`Math.random()` 去掉开头的 `0.`）。
String _createRequestKey() {
  final text = legacyNumberString(_random.nextDouble());
  return 'request__${text.substring(text.length < 2 ? text.length : 2)}';
}

/// 启动时接好音乐源通道并载入已导入的脚本列表。
Future<void> initUserApi(Map<String, dynamic> setting) async {
  wireUserApiChannel(musicUserApiChannel, 'music');
  setUserApiList(await getUserApiList());
}

/// 接好一个脚本通道的请求、响应与初始化事件，返回解除监听的函数。
///
/// [kind] 为 music、audio 或 platform。音乐源通道只认当前选中的源（`common.apiSource`）；
/// 音频源、平台源通道各自固定运行脚本 [scriptId]。
void Function() wireUserApiChannel(UserApiChannel channel, String kind, {String? scriptId}) {
  final sendAction = channel.sendAction;
  dynamic currentId() => scriptId ?? legacyProperty(settingState.setting, 'common.apiSource');
  final userApiRequestMap = <String, _PendingRequest>{};
  final scriptRequestMap = <dynamic, ScriptRequest>{};

  void cancelRequest(dynamic requestKey, String message) {
    final target = scriptRequestMap.remove(requestKey);
    if (target == null) return;
    target.abort();
  }

  // iOS 上无法连调试器，所以把音源脚本发出的网络请求写进错误日志（只记主机与路径，不记参数），
  // 「歌曲链接获取中」卡住时能看出停在哪个请求
  void iosLog(String msg) {
    if (Platform.isIOS) app_log.log.warn('[取链] $msg');
  }

  /// 代脚本发起网络请求，结果（或错误信息）以 `response` 动作回传给脚本。
  void sendScriptRequest(dynamic requestKey, dynamic url, dynamic options) {
    final req = fetchData(url, options);
    final target = Uri.tryParse(legacyString(url));
    final label = target == null ? '?' : '${target.host}${target.path}';
    final watch = Stopwatch()..start();
    iosLog('脚本请求 $label');
    req.request.then((response) {
      iosLog('脚本请求完成 $label ${legacyProperty(response, 'statusCode')} ${watch.elapsedMilliseconds}ms');
      sendAction('response', {
        'error': null,
        'requestKey': requestKey,
        'response': response,
      });
    }).catchError((Object err) {
      iosLog('脚本请求失败 $label ${_errMsg(err)} ${watch.elapsedMilliseconds}ms');
      sendAction('response', {
        'error': _errMsg(err),
        'requestKey': requestKey,
        'response': null,
      });
    }).whenComplete(() {
      scriptRequestMap.remove(requestKey);
    });
    scriptRequestMap[requestKey] = req;
  }

  /// 向脚本发送 `request` 并等待响应；[timeout] 内无响应或本类源被切换时以错误结束。
  Future<dynamic> sendUserApiRequest(Map<String, dynamic> data, {Duration timeout = const Duration(seconds: 20)}) {
    final requestKey = data['requestKey'] as String;
    late final Function handleApiUpdate;
    handleApiUpdate = ([dynamic apiId]) {
      // 只有本类源被切换时才作废请求：切换音频源不影响进行中的音乐源请求，反之亦然
      if (apiId != null && !legacyStrictEqual(apiId, currentId())) return;
      final target = userApiRequestMap.remove(requestKey);
      if (target == null) return;
      target.timeout.cancel();
      if (!target.completer.isCompleted) target.completer.completeError(const LegacyError('request failed'));
    };
    final completer = Completer<dynamic>();
    userApiRequestMap[requestKey] = _PendingRequest(
      completer,
      backgroundTimeout(timeout, () {
        final target = userApiRequestMap.remove(requestKey);
        if (target == null) return;
        iosLog('音源脚本 ${timeout.inSeconds} 秒未响应 ${legacyProperty(legacyProperty(data, 'data'), 'action')}');
        if (!target.completer.isCompleted) target.completer.completeError(const LegacyError('request timeout'));
      }),
    );
    try {
      sendAction('request', data);
    } catch (error, stack) {
      completer.completeError(error, stack);
    }
    stateEvent.on('apiSourceUpdated', handleApiUpdate);
    return completer.future.whenComplete(() {
      stateEvent.off('apiSourceUpdated', handleApiUpdate);
    });
  }

  void handleUserApiResponse(dynamic params) {
    final requestKey = legacyProperty(params, 'requestKey');
    final target = userApiRequestMap.remove(requestKey);
    if (target == null) return;
    target.timeout.cancel();
    if (target.completer.isCompleted) return;
    if (legacyTruthy(legacyProperty(params, 'status'))) {
      target.completer.complete(legacyProperty(params, 'result'));
    } else {
      final errorMessage = legacyProperty(params, 'errorMessage');
      target.completer.completeError(LegacyError(legacyNullish(errorMessage) ? 'failed' : legacyString(errorMessage)));
    }
  }

  Future<dynamic> request(String source, String action, Map<String, dynamic> songInfo, dynamic type) {
    return sendUserApiRequest({
      'requestKey': _createRequestKey(),
      'data': {
        'source': source,
        'action': action,
        'info': {'type': type, 'musicInfo': songInfo},
      },
    });
  }

  /// 失败时打印错误后原样抛出。
  Future<T> reportFailure<T>(Future<T> promise) => promise.catchError((Object error) {
    // ignore: avoid_print
    print(_errMsg(error));
    throw error;
  });

  /// 平台源接口失败时写错误日志后原样抛出。发布版看不到 print，而搜索、歌单等界面只显示「加载失败」。
  Future<T> reportPlatformFailure<T>(String source, String action, Future<T> promise) => promise.catchError((Object error) {
    app_log.log.warn('[平台源] $source $action 失败: ${_errMsg(error) ?? error}');
    throw error;
  });

  /// 处理脚本初始化结果：成功时按脚本声明的 sources 注册接口，失败时提示错误，最后通知等待方初始化已结束。
  void handleStateChange(dynamic params) {
    final status = legacyProperty(params, 'status');
    final errorMessage = legacyProperty(params, 'errorMessage');
    final info = legacyProperty(params, 'info');
    // 切换源之后，旧脚本迟到的初始化结果不能影响当前源的状态
    if (legacyTruthy(info) && !legacyStrictEqual(legacyProperty(info, 'id'), currentId())) return;
    setUserApiStatus(status, errorMessage, kind, scriptId);
    if (!legacyTruthy(info)) return;
    if (legacyTruthy(status)) {
      final sources = legacyProperty(info, 'sources');
      if (scriptId == null && legacyTruthy(sources)) {
        final declared = [
          for (final entry in legacyObjectEntries(sources))
            if (legacyJsonEqual(legacyProperty(entry.value, 'type'), 'music')) legacyString(entry.key),
        ];
        if (declared.isNotEmpty && declared.every((s) => userApiKindOfSource(s) == 'audio')) {
          // 旧版音频源脚本（没有 @type audio）被当成了音乐源，自动改归为音频源
          muselo.resolveApiInit(kind, false);
          reclassifyAsAudioSource(legacyString(legacyProperty(info, 'id')));
          return;
        }
      }
      if (kind == 'platform') {
        // 平台源的每个平台接口都由脚本实现，一次请求可能翻多页或重试，所以超时放宽到 90 秒
        final defs = <String, dynamic>{};
        if (legacyTruthy(sources)) {
          for (final entry in legacyObjectEntries(sources)) {
            final source = legacyString(entry.key);
            final sourceInfo = entry.value;
            if (sourceInfo is! Map || sourceInfo['type'] != 'platform') continue;
            defs[source] = PlatformDef(
              source: source,
              scriptId: scriptId!,
              actions: {for (final a in legacyIterable(sourceInfo['actions'])) legacyString(a)},
              meta: Map<String, dynamic>.from(sourceInfo),
              call: (action, actionInfo) => reportPlatformFailure(source, action, sendUserApiRequest({
                'requestKey': _createRequestKey(),
                'data': {'source': source, 'action': action, 'info': actionInfo},
              }, timeout: const Duration(seconds: 90)).then((res) => _responseProperty(res, 'data'))),
            );
          }
        }
        muselo.setScriptApis(kind, scriptId!, defs, const {});
      } else if (legacyTruthy(sources)) {
        final apis = <String, dynamic>{};
        final qualitys = <String, dynamic>{};
        for (final entry in legacyObjectEntries(sources)) {
          final source = entry.key;
          final sourceInfo = entry.value;
          final actions = legacyProperty(sourceInfo, 'actions');
          final sourceType = legacyProperty(sourceInfo, 'type');
          final sourceQualitys = legacyProperty(sourceInfo, 'qualitys');
          if (!legacyJsonEqual(sourceType, 'music')) continue;
          // 每类源只接管自己负责的平台：音乐源不覆盖 Bilibili/听友FM，音频源只提供这些平台
          if (userApiKindOfSource(legacyString(source)) != kind) continue;
          final api = SourceApi();
          apis[source] = api;
          for (final action in legacyIterable(actions)) {
            switch (action) {
              case 'musicUrl':
                api.getMusicUrl = (Map<String, dynamic> songInfo, [dynamic type = legacyUndefined]) => CancelableResult<Map<String, dynamic>>(
                      reportFailure(request(source, 'musicUrl', songInfo, type).then((res) => <String, dynamic>{'type': type, 'url': _responseProperty(_responseProperty(res, 'data'), 'url')})),
                    );
                break;
              case 'lyric':
                api.getLyric = (songInfo) => CancelableResult<dynamic>(
                      reportFailure(request(source, 'lyric', songInfo, sourceType).then((res) => _responseProperty(res, 'data'))),
                    );
                break;
              case 'pic':
                api.getPic = (songInfo) => CancelableResult<dynamic>(
                      reportFailure(request(source, 'pic', songInfo, sourceType).then((res) => _responseProperty(res, 'data'))),
                    );
                break;
              default:
                break;
            }
          }
          qualitys[source] = sourceQualitys;
        }
        if (scriptId == null) {
          muselo.setKindApis(kind, apis, qualitys);
        } else {
          muselo.setScriptApis(kind, scriptId, apis, qualitys);
        }
        stateEvent.apiSourceUpdated(currentId());
      }
    } else if (legacyTruthy(errorMessage)) {
      tipDialog(
        message: '${i18n.t('user_api__init_failed_alert', {'name': legacyProperty(info, 'name')})}\n${legacyString(errorMessage)}',
        btnText: i18n.t('ok'),
      );
    }
    if (scriptId == null) {
      muselo.resolveApiInit(kind, status);
    } else {
      scriptSettled(kind, scriptId);
    }
  }

  /// 脚本声明有新版本时提示用户，带更新地址时可跳转打开。
  void showUpdateAlert(dynamic params) {
    final name = legacyProperty(params, 'name');
    final updateLog = legacyProperty(params, 'log');
    final updateUrl = legacyProperty(params, 'updateUrl');
    if (legacyTruthy(updateUrl)) {
      confirmDialog(
        message: '${i18n.t('user_api_update_alert', {'name': name})}\n${legacyString(updateLog)}',
        confirmButtonText: i18n.t('user_api_update_alert_open_url'),
        cancelButtonText: i18n.t('close'),
      ).then((confirm) {
        if (!confirm) return;
        // 等对话框关闭动画结束再打开链接
        Timer(const Duration(milliseconds: 300), () {
          openUrl(updateUrl);
        });
      });
    } else {
      tipDialog(
        message: '${i18n.t('user_api_update_alert', {'name': name})}\n${legacyString(updateLog)}',
        btnText: i18n.t('ok'),
      );
    }
  }

  return channel.onScriptAction((event) {
    switch (event['action']) {
      case 'init':
        final data = legacyProperty(event, 'data');
        final em = legacyProperty(event, 'errorMessage');
        if (legacyTruthy(em)) legacySetProperty(data, 'errorMessage', em);
        handleStateChange(data);
        break;
      case 'response':
        handleUserApiResponse(legacyProperty(event, 'data'));
        break;
      case 'request':
        final data = legacyProperty(event, 'data');
        sendScriptRequest(legacyProperty(data, 'requestKey'), legacyProperty(data, 'url'), legacyProperty(data, 'options'));
        break;
      case 'cancelRequest':
        cancelRequest(legacyProperty(event, 'data'), 'request canceled');
        break;
      case 'showUpdateAlert':
        showUpdateAlert(legacyProperty(event, 'data'));
        break;
      case 'log':
        switch (event['type']) {
          case 'log':
          case 'info':
            log.info(event['log']);
            break;
          case 'error':
            log.error(event['log']);
            break;
          case 'warn':
            log.warn(event['log']);
            break;
        }
        break;
    }
  });
}

/// 提取错误的 message，对应 JS 里的 `err.message`。
dynamic _errMsg(Object err) {
  if (err is PlatformException) return err.message;
  if (err is ScriptFetchError) return err.message;
  if (err is StateError) return err.message;
  if (err is ArgumentError) return err.message;
  if (err is FormatException) return err.message;
  return legacyProperty(err, 'message');
}

/// 按 JS 语义读取响应属性：值为 null/undefined 时抛与 JS 相同文案的 TypeError。
dynamic _responseProperty(dynamic value, String key) {
  if (legacyNullish(value)) {
    throw LegacyError("Cannot read property '$key' of ${legacyString(value)}", name: 'TypeError');
  }
  return legacyProperty(value, key);
}
