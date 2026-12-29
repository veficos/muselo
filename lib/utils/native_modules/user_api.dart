import 'dart:async';
import 'dart:collection';
import 'dart:convert' show JsonCyclicError;

import 'user_api_engine.dart';

import '../../config/legacy_values.dart';
import '../legacy_json.dart';
import '../legacy_string.dart';
import '../legacy_undefined.dart';
import '../legacy_error.dart';
import '../legacy_object_property.dart';

/// 一个脚本运行通道：独立的 QuickJS 引擎、当前脚本信息与事件监听。
/// 音乐源共用一个通道；音频源 / 平台源的每个脚本各用一个通道，全部同时运行、互不影响。
class UserApiChannel {
  UserApiChannel() {
    _engine = UserApiEngine(
      (event) => scheduleMicrotask(() => _eventController.add({'name': 'api-action', ...event})),
    );
  }

  final _listeners = <void Function(Map<String, dynamic>)>[];
  final _eventController = StreamController<dynamic>.broadcast(sync: true);
  StreamSubscription<dynamic>? _subscription;
  Map<String, dynamic>? _loadScriptInfo;
  late final UserApiEngine _engine;

  /// 加载脚本（会替换该通道当前的脚本）。version / author / homepage 缺失时补为空串。
  void loadScript(Map<String, dynamic> info) {
    _loadScriptInfo = info;
    final payload = <String, dynamic>{};
    for (final key in ['id', 'name', 'description', 'version', 'author', 'homepage', 'script']) {
      var value = legacyProperty(info, key);
      if (['version', 'author', 'homepage'].contains(key) && legacyNullish(value)) value = '';
      if (value is! LegacyUndefined) payload[key] = value;
    }
    _engine.loadScript(payload);
  }

  /// 向脚本发送动作；[data] 按 JS JSON.stringify 规则编码，循环结构按原版抛 TypeError。
  void sendAction(String action, dynamic data) {
    final String encoded;
    try {
      encoded = legacyJsonEncode(data);
    } on JsonCyclicError {
      throw const LegacyError('cyclical structure in JSON object', name: 'TypeError');
    }
    _engine.sendAction(action, encoded);
  }

  // 解码事件数据后交给监听者：init 事件把脚本自报的 info 合并到加载时的脚本信息上；
  // 未允许更新提醒的脚本发来的 showUpdateAlert 被丢弃。
  void _consume(Map<String, dynamic> event, void Function(Map<String, dynamic>) handler) {
    final raw = legacyProperty(event, 'data');
    if (legacyTruthy(raw)) event['data'] = legacyJsonDecode(legacyString(raw));
    if (legacyJsonEqual(legacyProperty(event, 'action'), 'init')) {
      dynamic data = legacyProperty(event, 'data');
      final info = legacyProperty(data, 'info');
      final merged = legacySongCopy(_loadScriptInfo);
      if (legacyTruthy(info)) merged.addAll(legacySongCopy(info));
      if (data is Map) {
        data['info'] = merged;
      } else if (data is List) {
        if (data is! _EventArray) event['data'] = data = _EventArray(data);
        data.info = merged;
      }
    } else if (legacyJsonEqual(legacyProperty(event, 'action'), 'showUpdateAlert')) {
      if (_loadScriptInfo == null || !legacyTruthy(legacyProperty(_loadScriptInfo, 'allowShowUpdateAlert'))) return;
    }
    handler(event);
  }

  void _dispatch(dynamic rawEvent) {
    if (rawEvent is! Map || rawEvent['name'] != 'api-action') return;
    final event = Map<String, dynamic>.from(rawEvent)..remove('name');
    for (final registration in List<void Function(Map<String, dynamic>)>.of(_listeners)) {
      registration(event);
    }
  }

  /// 监听脚本发出的动作事件，返回取消函数（可重复调用）；最后一个监听移除时断开事件流。
  void Function() onScriptAction(void Function(Map<String, dynamic>) handler) {
    _subscription ??= _eventController.stream.listen(_dispatch);
    void registration(Map<String, dynamic> event) => _consume(event, handler);
    _listeners.add(registration);
    var removed = false;
    return () {
      if (removed) return;
      removed = true;
      _listeners.remove(registration);
      if (_listeners.isEmpty) {
        final subscription = _subscription;
        _subscription = null;
        unawaited(subscription?.cancel());
      }
    };
  }

  /// 销毁引擎并清除脚本信息。
  void destroy() {
    _loadScriptInfo = null;
    _engine.destroy();
  }
}

/// 当前音乐源脚本的通道。
final musicUserApiChannel = UserApiChannel();

// init 事件的数据为数组时，用它来承载额外的 info 属性（JS 数组可以挂命名属性）。
class _EventArray extends ListBase<dynamic> implements LegacyWritablePropertyObject {
  _EventArray(this.values);
  final List<dynamic> values;
  dynamic info = legacyUndefined;
  @override int get length => values.length;
  @override set length(int value) { values.length = value; }
  @override dynamic operator [](int index) => values[index];
  @override void operator []=(int index, dynamic value) { values[index] = value; }
  @override dynamic readProperty(String key) => key == 'info' ? info : legacyProperty(values, key);
  @override void writeProperty(String key,dynamic value) {
    if(key=='info') {info=value;} else {legacySetProperty(values,key,value);}
  }
}

