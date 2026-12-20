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
/// 音乐源用一个通道；每个音频源脚本各用一个通道，全部同时运行、互不影响。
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

  void sendAction(String action, dynamic data) {
    final String encoded;
    try {
      encoded = legacyJsonEncode(data);
    } on JsonCyclicError {
      throw const LegacyError('cyclical structure in JSON object', name: 'TypeError');
    }
    _engine.sendAction(action, encoded);
  }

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

  void destroy() {
    _loadScriptInfo = null;
    _engine.destroy();
  }
}

/// 当前音乐源脚本的通道。
final musicUserApiChannel = UserApiChannel();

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

