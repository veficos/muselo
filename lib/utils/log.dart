import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'fs.dart';
import 'native_modules/utils.dart' as native;

enum _LogArgument { omitted }

const Object omittedLogArgument = _LogArgument.omitted;

String get _logPath => '$temporaryDirectoryPath/error.log';

class _LogItem {
  final Future<String> time;
  final String type;
  final String text;
  _LogItem(this.time, this.type, this.text);
}

List<_LogItem>? _tempLog = [];

/// 是否记录日志（设置 common.isEnableLog，默认关闭）。读出设置前为 null，先缓冲；关闭时什么都不记。
bool? _enabled;
bool _fileReady = false;

/// 读出设置或用户切换开关时调用。关闭会丢弃缓冲并清空已有日志文件。
void setLogEnabled(bool enabled) {
  _enabled = enabled;
  if (!enabled) unawaited(clearLogs().catchError((_) {}));
  _flush();
}

/// 日志文件就绪且已知开关状态后，处理启动早期缓冲的日志：开启则写入，关闭则丢弃。
void _flush() {
  if (!_fileReady || _enabled == null) return;
  final pending = _tempLog;
  _tempLog = null;
  if (_enabled == true && pending != null && pending.isNotEmpty) _writeLog(pending);
}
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

Future<String> getLogs() => _fileOperation(readFile);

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

class Log {
  void _add(String type, List<Object?> msgs) {
    if (_enabled == false) return;
    final msg = _fmt(msgs);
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

final log = Log();
