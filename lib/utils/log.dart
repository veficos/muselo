import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'fs.dart';
import 'native_modules/utils.dart' as native;

// 错误日志：写入临时目录的 error.log，「设置 › 错误日志」展示其内容。

enum _LogArgument { omitted }

/// 表示「未传该参数」的哨兵值，用来区分显式传入的 null。
const Object omittedLogArgument = _LogArgument.omitted;

String get _logPath => '$temporaryDirectoryPath/error.log';

class _LogItem {
  final Future<String> time;
  final String type;
  final String text;
  _LogItem(this.time, this.type, this.text);
}

// 启动早期的日志缓冲；日志文件就绪且开关已知后置为 null，之后直接写文件。
List<_LogItem>? _tempLog = [];

// 是否记录日志（设置项 common.isEnableLog，默认关闭）。读到设置前为 null，此时先缓冲；关闭后什么都不记。
bool? _enabled;
bool _fileReady = false;

/// 读到设置或用户切换开关时调用。关闭时丢弃缓冲并清空已有日志文件。
void setLogEnabled(bool enabled) {
  _enabled = enabled;
  if (!enabled) unawaited(clearLogs().catchError((_) {}));
  _flush();
}

// 日志文件就绪且开关状态已知后，处理启动早期缓冲的日志：开启则写入，关闭则丢弃。
void _flush() {
  if (!_fileReady || _enabled == null) return;
  final pending = _tempLog;
  _tempLog = null;
  if (_enabled == true && pending != null && pending.isNotEmpty) _writeLog(pending);
}
// 所有文件操作串行执行；前一个失败不影响后续操作。
Future<void> _fileOperations = Future<void>.value();

Future<T> _fileOperation<T>(Future<T> Function(String path) action) {
  final path = _logPath;
  final operation = _fileOperations.then((_) => action(path));
  _fileOperations = operation.then<void>(
    (_) {},
    onError: (Object error, StackTrace stack) {},
  );
  return operation;
}

void _writeLog(List<_LogItem> items) {
  _fileOperation((path) async {
    final lines = <String>[];
    for (final item in items) {
      lines.add('${await item.time} ${item.type} ${item.text}');
    }
    final msg = lines.join('\n----muselo log----\n');
    // ignore: avoid_print
    print(msg);
    await appendFile(path, '\n----muselo log----\n$msg');
  }).catchError((_) {});
}

/// 确保日志文件存在，然后处理缓冲的日志。
Future<void> init() async {
  try {
    await _fileOperation((path) async {
      if (!await existsFile(path)) await writeFile(path, '');
    });
    _fileReady = true;
    _flush();
  } catch (e) {
    // ignore: avoid_print
    print(e);
  }
}

/// 读取日志文件全文。
Future<String> getLogs() => _fileOperation(readFile);

/// 清空日志文件。
Future<void> clearLogs() => _fileOperation((path) async {
  await unlink(path);
  await writeFile(path, '');
});

String _fmt(List<Object?> msgs) => msgs
    .map((m) {
      if (m is String) return m;
      if (m is Error) return '${m.toString()}\n${m.stackTrace ?? ''}';
      if (m is Exception) return m.toString();
      try {
        return jsonEncode(m);
      } catch (_) {
        return m.toString();
      }
    })
    .join(' ');

// 时间戳：Android 由原生按系统格式输出，失败或其他平台用 y/M/d HH:mm:ss。
Future<String> _now() async {
  final d = DateTime.now();
  if (Platform.isAndroid) {
    try {
      return await native.formatLogTime(d.millisecondsSinceEpoch);
    } catch (_) {
    }
  }
  return '${d.year}/${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
}

/// 日志记录器，最多接收 4 个任意类型的参数，按空格拼接（非字符串转 JSON）。
class Log {
  void _add(String type, List<Object?> msgs) {
    if (_enabled == false) return;
    final msg = _fmt(msgs);
    // 带 %c 样式占位符的是控制台彩色输出，不写入文件。
    if (type == 'LOG' && msg.startsWith('%c')) return;
    final time = _now();
    if (_tempLog != null) {
      _tempLog!.add(_LogItem(time, type, msg));
    } else {
      _writeLog([_LogItem(time, type, msg)]);
    }
  }

  void info([
    Object? a = omittedLogArgument,
    Object? b = omittedLogArgument,
    Object? c = omittedLogArgument,
    Object? d = omittedLogArgument,
  ]) => _add(
    'LOG',
    [a, b, c, d].where((e) => !identical(e, omittedLogArgument)).toList(),
  );
  void warn([
    Object? a = omittedLogArgument,
    Object? b = omittedLogArgument,
    Object? c = omittedLogArgument,
    Object? d = omittedLogArgument,
  ]) => _add(
    'WARN',
    [a, b, c, d].where((e) => !identical(e, omittedLogArgument)).toList(),
  );
  void error([
    Object? a = omittedLogArgument,
    Object? b = omittedLogArgument,
    Object? c = omittedLogArgument,
    Object? d = omittedLogArgument,
  ]) => _add(
    'ERROR',
    [a, b, c, d].where((e) => !identical(e, omittedLogArgument)).toList(),
  );
}

/// 全局日志记录器。
final log = Log();
