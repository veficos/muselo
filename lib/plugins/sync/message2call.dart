import 'dart:async';
import 'dart:math';
import '../../utils/native_modules/timing.dart' show nativeTimeoutMilliseconds;
import '../../config/legacy_values.dart' show legacyTruthy, legacyNumber;
import '../../utils/legacy_undefined.dart';
import '../../utils/legacy_string.dart';

/// 将 Dart 异常转换为与 JS `err.message` 等价的文本
String errorMessage(Object? err) {
  if (err == null) return '';
  if (err is Msg2CallError) return err.message;
  final s = err.toString();
  if (s.startsWith('Exception: ')) return s.substring('Exception: '.length);
  return s;
}

/// 对应 JS `new Error(message)`
class Msg2CallError implements Exception {
  final String message;
  Msg2CallError(this.message);
  @override
  String toString() => message;
}

typedef Msg2CallSendMessage = void Function(Map<String, dynamic> data);
typedef Msg2CallOnError =
    void Function(Object error, List<String> path, String? groupName);
typedef Msg2CallOnCallBeforeParams = dynamic Function(dynamic rawArgs);

class Msg2CallOptions {
  /// 暴露给对端调用的对象：值可以是 Function、嵌套 Map 或普通值
  final Map<String, dynamic> funcsObj;
  final Msg2CallSendMessage sendMessage;
  final Msg2CallOnError? onError;

  /// 调用超时（毫秒），默认 120 * 1000
  final int? timeout;
  final Msg2CallOnCallBeforeParams? onCallBeforeParams;
  const Msg2CallOptions({
    required this.funcsObj,
    required this.sendMessage,
    this.onError,
    this.timeout,
    this.onCallBeforeParams,
  });
}

List<dynamic> syncCallArguments(dynamic args) {
  if (args is List) return args;
  if (args is String) return args.runes.map(String.fromCharCode).toList();
  if (legacyNullish(args)) {
    throw Msg2CallError('Cannot convert ${legacyString(args)} value to object');
  }
  throw Msg2CallError(
    'Invalid attempt to spread non-iterable instance.\n'
    'In order to be iterable, non-array objects must have a [Symbol.iterator]() method.',
  );
}

class _Handler {
  final void Function(String? err, dynamic data) fn;
  Timer? timeout;
  _Handler(this.fn);
}

class _QueueGroup {
  bool handling = false;
  final List<(void Function(), void Function(Object error))> queue = [];
}

final _random = Random();

/// 对应 String(Math.random()).substring(2)
String _randomDigits() {
  final sb = StringBuffer();
  final len = 15 + _random.nextInt(3);
  for (var i = 0; i < len; i++) {
    sb.write(_random.nextInt(10));
  }
  return sb.toString();
}

class _FuncsTools {
  late Map<String, dynamic> funcsObj;
  final Map<String, _Handler> events = {};
  final Map<String, _QueueGroup> queueGroups = {};
  late Msg2CallSendMessage sendMessage;
  Msg2CallOnError onError = (_, _, _) {};
  Msg2CallOnCallBeforeParams? onCallBeforeParams;
  int timeout = 120 * 1000;

  void init(Msg2CallOptions options) {
    funcsObj = options.funcsObj;
    sendMessage = options.sendMessage;
    if (options.timeout != null) timeout = options.timeout!;
    if (options.onError != null) onError = options.onError!;
    if (options.onCallBeforeParams != null) {
      onCallBeforeParams = options.onCallBeforeParams;
    }
  }

  List<dynamic> _applyArgs(dynamic args) {
    if (legacyNullish(args)) return [];
    if (args is List) return List<dynamic>.from(args);
    if (args is Map) {
      final length = legacyNumber(legacyProperty(args, 'length'));
      final count = length.isNaN || length <= 0 ? 0 : length.floor();
      return [for (var i = 0; i < count; i++) legacyProperty(args, '$i')];
    }
    throw Msg2CallError("Can't apply() with non-object arguments list");
  }

  dynamic _responseError(Object error) {
    if (error is LegacyPropertyObject) return error.readProperty('message');
    if (error is Map ||
        error is List ||
        error is String ||
        error is num ||
        error is bool) {
      return legacyProperty(error, 'message');
    }
    return errorMessage(error);
  }

  Future<void> handleResponseData(
    dynamic eventName,
    List<dynamic> path,
    dynamic args,
  ) async {
    dynamic obj = funcsObj;
    final name = legacyString(path.removeLast());
    for (final n in path) {
      obj = legacyProperty(obj, legacyString(n));
      if (obj is LegacyUndefined) {
        sendMessage({'name': eventName, 'error': '$name is not defined'});
        return;
      }
    }
    final target = legacyProperty(obj, name);
    if (target is Function) {
      dynamic result;
      try {
        final callArgs = _applyArgs(
          onCallBeforeParams == null ? args : onCallBeforeParams!(args),
        );
        result = await Function.apply(target, callArgs);
      } catch (err) {
        final message = _responseError(err);
        sendMessage({
          'name': eventName,
          if (message is! LegacyUndefined) 'error': message,
        });
        return;
      }
      sendMessage({
        'name': eventName,
        'error': null,
        if (result is! LegacyUndefined) 'data': result,
      });
    } else if (target is LegacyUndefined) {
      sendMessage({'name': eventName, 'error': '$name is not defined'});
    } else {
      sendMessage({'name': eventName, 'error': null, 'data': target});
    }
  }

  void handleGroupNextTask(String groupName, [Object? error]) {
    Timer.run(() {
      final group = queueGroups[groupName]!;
      group.handling = false;
      if (group.queue.isNotEmpty) {
        final next = group.queue.removeAt(0);
        if (error == null) {
          next.$1();
        } else {
          next.$2(error);
        }
      }
    });
  }

  /// [data] 为 null 表示不发送 data 字段（对应 JS 中以属性 await 的方式取值）
  Future<dynamic> getData(
    String? groupName,
    List<String> pathname, [
    List<dynamic>? data,
  ]) async {
    final eventName = '${pathname.join('.')}__${_randomDigits()}';
    if (groupName != null) {
      final group = queueGroups[groupName]!;
      if (group.handling) {
        final c = Completer<void>();
        group.queue.add((
          () => c.complete(),
          (Object error) {
            c.completeError(error);
            onError(error, pathname, groupName);
            handleGroupNextTask(groupName, error);
          },
        ));
        await c.future;
      }
      group.handling = true;
    }
    final completer = Completer<dynamic>();
    late final _Handler handler;
    handler = _Handler((err, d) {
      handler.timeout?.cancel();
      events.remove(eventName);
      if (err == null) {
        if (!completer.isCompleted) completer.complete(d);
      } else {
        final error = Msg2CallError(err);
        onError(error, pathname, groupName);
        if (!completer.isCompleted) completer.completeError(error);
      }
    });
    events[eventName] = handler;
    handler.timeout = nativeTimeoutMilliseconds(timeout, () {
      handler.timeout = null;
      handler.fn('timeout', null);
    });
    try {
      sendMessage({'name': eventName, 'path': pathname, 'data': ?data});
    } catch (error, stack) {
      if (!completer.isCompleted) completer.completeError(error, stack);
    }

    var future = completer.future;
    if (groupName != null) {
      future = future
          .then((d) {
            handleGroupNextTask(groupName);
            return d;
          })
          .catchError((Object error, StackTrace stack) {
            handleGroupNextTask(groupName, error);
            return Future<dynamic>.error(error, stack);
          });
    }
    return future;
  }

  void handleGetData(dynamic name, dynamic err, dynamic data) {
    final handler = events[name];
    if (handler != null) {
      handler.fn(legacyNullish(err) ? null : legacyString(err), data);
    }
  }

  void onMessage(dynamic message) {
    if (message is! Map) return;
    final name = message['name'];
    if (!legacyTruthy(name)) return;
    final path = message['path'];
    if (path is List && path.isNotEmpty) {
      unawaited(
        handleResponseData(
          name,
          path,
          legacyProperty(message, 'data'),
        ).catchError((Object _) {}),
      );
    } else {
      handleGetData(
        name,
        legacyProperty(message, 'error'),
        legacyProperty(message, 'data'),
      );
    }
  }

  void onDestroy() {
    while (events.isNotEmpty) {
      final handler = events.values.first;
      handler.fn('destroy', null);
    }
  }
}

/// 远程代理对象（对应 JS Proxy）
/// - `remote.invoke(['a', 'b'], [args])`：调用远程方法
/// - 也支持动态调用：`(remote as dynamic).onListSyncAction(action)`
class Msg2CallRemote {
  final _FuncsTools _tools;
  final String? groupName;
  Msg2CallRemote._(this._tools, this.groupName);

  Future<dynamic> invoke(List<String> path, [List<dynamic> args = const []]) =>
      _tools.getData(groupName, [...path], List<dynamic>.from(args));

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) {
      final name = invocation.memberName
          .toString()
          .replaceFirst('Symbol("', '')
          .replaceFirst('")', '');
      return invoke([name], invocation.positionalArguments);
    }
    return super.noSuchMethod(invocation);
  }
}

class Msg2Call {
  final _FuncsTools _tools;
  Msg2Call._(this._tools);

  /// create remote proxy object of queue calls
  Msg2CallRemote createQueueRemote(String groupName) {
    _tools.queueGroups[groupName] = _QueueGroup();
    return Msg2CallRemote._(_tools, groupName);
  }

  /// on message function
  void message(dynamic data) => _tools.onMessage(data);

  /// destroy
  void destroy() => _tools.onDestroy();
}

Msg2Call createMsg2call(Msg2CallOptions options) {
  final tools = _FuncsTools()..init(options);
  return Msg2Call._(tools);
}
