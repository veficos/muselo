import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;
import 'package:quickjs_engine/quickjs_engine.dart';

/// 主题脚本的执行器：在独立 isolate 里用 QuickJS 运行主题脚本。
///
/// 每个任务都新建一个 QuickJS 运行时，先执行 `assets/script/theme-runtime.js`，再执行主题脚本，
/// 最后调用 `__museloThemeHost.describe()` 或 `render(ctx)` 取回 JSON。
/// QuickJS 绑定没有中断回调，死循环只能整个杀掉 isolate，所以每批任务都有超时；
/// 超时的批次会逐个重跑，只让出问题的那个脚本失败。

const _runtimeAsset = 'assets/script/theme-runtime.js';
const _memoryLimit = 32 * 1024 * 1024;
const _jobTimeout = Duration(seconds: 3);

enum ThemeJobKind { describe, render }

class ThemeJob {
  final String script;
  final ThemeJobKind kind;

  /// render 的上下文：{dark, options, platform, locale}。
  final Map<String, dynamic>? context;
  const ThemeJob.describe(this.script) : kind = ThemeJobKind.describe, context = null;
  const ThemeJob.render(this.script, Map<String, dynamic> this.context) : kind = ThemeJobKind.render;
}

class ThemeJobResult {
  final Map<String, dynamic>? data;
  final String? error;
  const ThemeJobResult.ok(Map<String, dynamic> this.data) : error = null;
  const ThemeJobResult.fail(String this.error) : data = null;
  bool get ok => error == null;
}

final Map<String, String> _runtimeScripts = {};

Future<String> _loadRuntime(String asset) async => _runtimeScripts[asset] ??= await rootBundle.loadString(asset);

/// 依次执行 [jobs]，结果与输入一一对应；单个脚本出错不影响其他任务。
Future<List<ThemeJobResult>> runThemeJobs(List<ThemeJob> jobs) => runHostedScriptJobs(_runtimeAsset, '__museloThemeHost', jobs);

/// 同一套执行方式跑其他种类的宿主脚本（例如均衡器）：先执行运行时 [runtimeAsset]，再执行脚本，
/// 最后调用全局对象 [host] 的 describe() / render(ctx)，二者都返回 JSON 字符串。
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
