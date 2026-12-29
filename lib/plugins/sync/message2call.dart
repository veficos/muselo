import 'dart:async';
import 'dart:math';
import '../../config/legacy_values.dart' show legacyTruthy, legacyNumber;
import '../../utils/legacy_undefined.dart';
import '../../utils/legacy_string.dart';

// 基于消息的双向 RPC（移植自 JS 的 message2call），同步连接在其上互相调用对方暴露的方法。
//
// 调用消息为 {name, path, data}，name 是「路径__随机数」形式的唯一事件名；响应消息为 {name, error, data}。
// 收到带 path 的消息视为对端调用，否则视为对本端某次调用的响应。

/// 把异常转成与 JS `err.message` 等价的文本（去掉 Dart 的 `Exception: ` 前缀）。
String errorMessage(Object? err) {
  if (err == null) return '';
  if (err is Msg2CallError) return err.message;
  final s = err.toString();
  if (s.startsWith('Exception: ')) return s.substring('Exception: '.length);
  return s;
}

/// 对应 JS 的 `new Error(message)`，toString 只输出消息本身。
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

/// [createMsg2call] 的配置。
class Msg2CallOptions {
  /// 暴露给对端调用的对象；值可以是 Function、嵌套 Map 或普通值（直接作为返回数据）。
  final Map<String, dynamic> funcsObj;

  /// 把消息发给对端。
  final Msg2CallSendMessage sendMessage;

  /// 本端发起的调用失败时回调。
  final Msg2CallOnError? onError;

  /// 本端发起调用的超时（毫秒），默认 120 * 1000。
  final int? timeout;

  /// 对端调用本端方法前，用它把原始参数转换成实际参数列表（例如在前面插入 socket）。
  final Msg2CallOnCallBeforeParams? onCallBeforeParams;
  const Msg2CallOptions({
    required this.funcsObj,
    required this.sendMessage,
    this.onError,
    this.timeout,
    this.onCallBeforeParams,
  });
}

/// 按 JS 展开运算符 `...args` 的语义把参数转成列表：字符串按字符拆开，其他不可迭代的值抛出与 JS 相同措辞的错误。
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

// 队列组：同一组内的调用串行执行，前一个完成后才发出下一个。
class _QueueGroup {
  bool handling = false;
  final List<(void Function(), void Function(Object error))> queue = [];
}

final _random = Random();

// 模拟 JS 的 String(Math.random()).substring(2)，生成 15~17 位随机数字。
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

  // 模拟 JS Function.prototype.apply 对参数列表的处理：类数组对象按 length 取值。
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

  // 处理对端调用：沿 path 找到目标，是函数则调用并回传结果或错误，否则直接回传其值。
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

  // 发起一次远程调用并等待响应。[data] 为 null 时不发送 data 字段，对应 JS 中直接 await 远程属性取值的写法。
  // 指定 [groupName] 时排队串行执行；超时或连接销毁时以错误结束。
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
    handler.timeout = Timer(Duration(milliseconds: timeout), () {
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

  // 让所有等待中的调用以 destroy 错误结束。
  void onDestroy() {
    while (events.isNotEmpty) {
      final handler = events.values.first;
      handler.fn('destroy', null);
    }
  }
}

/// 远程方法代理，替代 JS 版的 Proxy；`remote.invoke(['a', 'b'], [args])` 调用对端的 a.b(args)。
class Msg2CallRemote {
  final _FuncsTools _tools;
  final String? groupName;
  Msg2CallRemote._(this._tools, this.groupName);

  Future<dynamic> invoke(List<String> path, [List<dynamic> args = const []]) =>
      _tools.getData(groupName, [...path], List<dynamic>.from(args));
}

/// 一条连接上的 RPC 实例。
class Msg2Call {
  final _FuncsTools _tools;
  Msg2Call._(this._tools);

  /// 创建一个队列组的远程代理，经它发起的调用按顺序串行执行。
  Msg2CallRemote createQueueRemote(String groupName) {
    _tools.queueGroups[groupName] = _QueueGroup();
    return Msg2CallRemote._(_tools, groupName);
  }

  /// 交给它处理从对端收到的已解码消息。
  void message(dynamic data) => _tools.onMessage(data);

  /// 连接关闭时调用，结束所有等待中的调用。
  void destroy() => _tools.onDestroy();
}

/// 按 [options] 创建 RPC 实例。
Msg2Call createMsg2call(Msg2CallOptions options) {
  final tools = _FuncsTools()..init(options);
  return Msg2Call._(tools);
}
