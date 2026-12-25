import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;
import 'package:quickjs_engine/quickjs_engine.dart';

// 主题脚本执行器：在独立 isolate 中用 QuickJS 运行主题脚本。
//
// 每个任务新建一个 QuickJS 运行时：先执行 `assets/script/theme-runtime.js`，再执行主题脚本，
// 最后调用 `__museloThemeHost.describe()` 或 `render(ctx)` 取回 JSON 字符串。
// QuickJS 绑定没有中断回调，遇到死循环只能杀掉整个 isolate，所以每批任务都设了超时；
// 批次超时后逐个重跑，只让出问题的那个脚本失败。

const _runtimeAsset = 'assets/script/theme-runtime.js';
/// 单个运行时的内存上限（字节）。
const _memoryLimit = 32 * 1024 * 1024;
/// 每个任务的时间预算；一批任务的总超时按任务数累加。
const _jobTimeout = Duration(seconds: 3);

/// 任务类型：describe 取主题元信息，render 按上下文生成主题数据。
enum ThemeJobKind { describe, render }

/// 一个待执行的宿主脚本任务。
class ThemeJob {
  final String script;
  final ThemeJobKind kind;

  /// render 的上下文 `{dark, options, platform, locale}`；describe 时为 null。
  final Map<String, dynamic>? context;
  const ThemeJob.describe(this.script) : kind = ThemeJobKind.describe, context = null;
  const ThemeJob.render(this.script, Map<String, dynamic> this.context) : kind = ThemeJobKind.render;
}

/// 任务结果：成功时 [data] 为解析后的 JSON 对象，失败时 [error] 为错误信息（含 JS 栈）。
class ThemeJobResult {
  final Map<String, dynamic>? data;
  final String? error;
  const ThemeJobResult.ok(Map<String, dynamic> this.data) : error = null;
  const ThemeJobResult.fail(String this.error) : data = null;
  bool get ok => error == null;
}

/// 运行时脚本按 asset 路径缓存，只从 bundle 读一次。
final Map<String, String> _runtimeScripts = {};

Future<String> _loadRuntime(String asset) async => _runtimeScripts[asset] ??= await rootBundle.loadString(asset);

/// 执行主题脚本任务 [jobs]，结果与输入按顺序一一对应；单个脚本出错或超时不影响其他任务。
Future<List<ThemeJobResult>> runThemeJobs(List<ThemeJob> jobs) => runHostedScriptJobs(_runtimeAsset, '__museloThemeHost', jobs);

/// 以同样方式运行其他种类的宿主脚本（例如均衡器）：先执行运行时 [runtimeAsset]，再执行脚本，
/// 最后调用全局对象 [host] 的 `describe()` / `render(ctx)`，二者都必须返回 JSON 字符串。
Future<List<ThemeJobResult>> runHostedScriptJobs(String runtimeAsset, String host, List<ThemeJob> jobs) async {
  if (jobs.isEmpty) return const [];
  final runtime = await _loadRuntime(runtimeAsset);
  Future<List<ThemeJobResult>> run(List<ThemeJob> batch, Duration timeout) => _runBatch(runtime, host, batch, timeout);
  try {
    return await run(jobs, _jobTimeout * jobs.length);
  } on TimeoutException {
    if (jobs.length == 1) return const [ThemeJobResult.fail('Script timed out')];
    final out = <ThemeJobResult>[];
    for (final job in jobs) {
      try {
        out.addAll(await run([job], _jobTimeout));
      } on TimeoutException {
        out.add(const ThemeJobResult.fail('Script timed out'));
      }
    }
    return out;
  }
}

/// 在一个新 isolate 里顺序跑完 [jobs]；超时抛 [TimeoutException]，无论结果如何最后都杀掉 isolate。
Future<List<ThemeJobResult>> _runBatch(String runtime, String host, List<ThemeJob> jobs, Duration timeout) async {
  final port = ReceivePort('ThemeEngine');
  Isolate? isolate;
  try {
    final payload = [
      for (final j in jobs) [j.script, j.kind.index, j.context == null ? null : jsonEncode(j.context)],
    ];
    isolate = await Isolate.spawn(_engineMain, [port.sendPort, runtime, payload, host], debugName: 'ThemeEngine', onExit: port.sendPort);
    final message = await port.first.timeout(timeout);
    if (message is! List) throw StateError('Theme engine exited unexpectedly');
    return [
      for (final r in message)
        if ((r as List)[0] == true)
          ThemeJobResult.ok((jsonDecode(r[1] as String) as Map).cast<String, dynamic>())
        else
          ThemeJobResult.fail(r[1].toString()),
    ];
  } finally {
    isolate?.kill(priority: Isolate.immediate);
    port.close();
  }
}

/// isolate 入口：args 为 `[SendPort, 运行时脚本, 任务列表, host 名]`，回传 `[[ok, JSON 或错误信息], ...]`。
void _engineMain(List args) {
  final send = args[0] as SendPort;
  final runtime = args[1] as String;
  final jobs = args[2] as List;
  final host = args[3] as String;
  final results = <List>[];
  for (final raw in jobs) {
    final job = raw as List;
    QuickJsRuntime2? rt;
    try {
      rt = QuickJsRuntime2(memoryLimit: _memoryLimit);
      _eval(rt, runtime, 'runtime.js');
      _eval(rt, job[0] as String, 'script.js');
      final call = job[1] == ThemeJobKind.describe.index ? '$host.describe()' : '$host.render(${jsonEncode(job[2] as String)})';
      final value = _eval(rt, call, 'host');
      if (value is! String) throw StateError('Host call returned ${value.runtimeType}');
      results.add([true, value]);
    } catch (e) {
      results.add([false, _message(e)]);
    } finally {
      try {
        rt?.dispose();
      } catch (_) {}
    }
  }
  send.send(results);
}

Object? _eval(QuickJsRuntime2 rt, String code, String name) {
  final result = rt.evaluate(code, name: name);
  if (result.isError) throw result.rawResult ?? result.stringResult;
  return result.rawResult;
}

String _message(Object error) {
  if (error is JSError) {
    final stack = error.stack.trim();
    return stack.isEmpty ? error.message : '${error.message}\n$stack';
  }
  return error.toString();
}
