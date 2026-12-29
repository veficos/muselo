import 'dart:async';
import 'dart:convert';
import 'dart:io' show RawZLibFilter, ZLibCodec, GZipCodec;
import 'dart:isolate';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:flutter/services.dart' show rootBundle;
import 'package:quickjs_engine/quickjs_engine.dart';

import '../crypto_utils.dart';

// 线程间消息码，沿用原版 Android HandlerWhat.java 的取值。
abstract final class _What {
  static const action = 1000;
  static const initFailed = 500;
  static const initSuccess = 200;
  static const destroy = 98;
  static const log = 1001;
}

/// 接收引擎事件（`{action, data}` 或 `{action: 'log', type, log}`）的回调。
typedef UserApiEventSink = void Function(Map<String, dynamic> event);

String? _preloadScript;

// 对应原版 QuickJS.getPreloadScript()：读取 assets/script/user-api-preload.js，缓存结果；读取失败返回 null。
Future<String?> _loadPreloadScript() async {
  try {
    return _preloadScript ??= await rootBundle.loadString(
      'assets/script/user-api-preload.js',
    );
  } catch (_) {
    return null;
  }
}

/// 移植自原版 Android UserApiModule + JsHandler：持有运行脚本的 JavaScript 线程（独立 isolate），
/// 并把线程发回的消息转成 `api-action` 事件。
class UserApiEngine {
  UserApiEngine(this._sink);
  final UserApiEventSink _sink;
  _JavaScriptThread? _thread;

  /// 在新线程中加载脚本；已有线程会先被销毁。
  void loadScript(Map<String, dynamic> info) {
    if (_thread != null) destroy();
    _thread = _JavaScriptThread(info, _handleMessage)..start();
  }

  /// 把动作（[info] 为 JSON 字符串）发给脚本线程；没有线程时返回 false。线程尚未就绪时消息先排队。
  bool sendAction(String action, String info) {
    final thread = _thread;
    if (thread == null) return false;
    thread.send([_What.action, action, info]);
    return true;
  }

  /// 停止脚本线程。
  void destroy() {
    final thread = _thread;
    if (thread == null) return;
    _thread = null;
    thread.stop();
  }

  void _handleMessage(List message) {
    switch (message[0] as int) {
      case _What.initSuccess:
        break;
      case _What.initFailed:
        final errorMessage = message[1] as String?;
        _sink({
          'action': 'init',
          'errorMessage': errorMessage,
          'data':
              '{ "info": null, "status": false, "errorMessage": "Create JavaScript Env Failed" }',
        });
        _sink({'action': 'log', 'type': 'error', 'log': errorMessage});
        break;
      case _What.action:
        _sink({'action': message[1], 'data': message[2]});
        break;
      case _What.log:
        _sink({'action': 'log', 'type': message[1], 'log': message[2]});
        break;
    }
  }
}

// 对应原版 JavaScriptThread：在独立 isolate 中运行 QuickJS，主 isolate 侧负责消息排队与转发。
class _JavaScriptThread {
  _JavaScriptThread(this._info, this._onMessage);
  final Map<String, dynamic> _info;
  final void Function(List) _onMessage;
  final _pending = <List>[];
  final _fromJs = ReceivePort('UserApi JavaScriptThread events');
  SendPort? _toJs;
  Isolate? _isolate;
  bool _stopped = false;
  // 是否已向上报告过 init（成功或失败）。
  bool _initReported = false;

  // 对应原版 JavaScriptThread 的未捕获异常处理：作为脚本错误日志上报。
  final _errors = ReceivePort('UserApi JavaScriptThread errors');

  void _report(List message) {
    final what = message[0] as int;
    if (what == _What.initFailed || (what == _What.action && message[1] == 'init')) {
      _initReported = true;
    }
    _onMessage(message);
  }

  void start() {
    _errors.listen((error) {
      if (_stopped) return;
      final e = error as List;
      final text = 'Uncaught exception in JavaScriptThread: ${e[0]}\n${e[1]}';
      _onMessage([_What.log, 'error', text]);
      // 线程在脚本 init 之前崩溃（例如 iOS 上 QuickJS 桥接符号解析失败）时，原实现只记日志，
      // apiInitPromise 永远不结束，取链接一直停在「歌曲链接获取中」。所以这里补报一次初始化失败。
      if (!_initReported) _report([_What.initFailed, text]);
    });
    _fromJs.listen((message) {
      if (message is SendPort) {
        _toJs = message;
        for (final m in _pending) {
          message.send(m);
        }
        _pending.clear();
        return;
      }
      if (_stopped) return;
      _report(message as List);
    });
    unawaited(() async {
      final preload = await _loadPreloadScript();
      if (_stopped) {
        _errors.close();
        return _fromJs.close();
      }
      try {
        _isolate = await Isolate.spawn(
          _jsThreadMain,
          [_fromJs.sendPort, _info, preload],
          debugName: 'JavaScriptThread',
          errorsAreFatal: false,
          onError: _errors.sendPort,
        );
        if (_stopped) _isolate?.kill(priority: Isolate.immediate);
      } catch (error) {
        if (!_stopped) _report([_What.initFailed, error.toString()]);
      }
    }());
  }

  void send(List message) {
    final port = _toJs;
    if (port == null) {
      _pending.add(message);
    } else {
      port.send(message);
    }
  }

  // 对应原版 JavaScriptThread.stopThread()：丢弃排队中的消息，由脚本线程自己释放引擎后退出。
  void stop() {
    _stopped = true;
    _pending.clear();
    _toJs?.send(const [_What.destroy]);
    _fromJs.close();
    _errors.close();
  }
}

// 脚本 isolate 入口：args 为 [主 isolate 的 SendPort, 脚本信息, 预加载脚本]。
void _jsThreadMain(List args) {
  final toMain = args[0] as SendPort;
  final info = (args[1] as Map).cast<String, dynamic>();
  final preload = args[2] as String?;

  final inbox = ReceivePort('UserApi JavaScriptThread');
  toMain.send(inbox.sendPort);

  final executor = _QuickJS(toMain);
  final result = executor.loadScript(info, preload);
  if (result.isEmpty) {
    toMain.send(const [_What.initSuccess]);
  } else {
    toMain.send([_What.initFailed, result]);
  }

  inbox.listen((message) {
    final m = message as List;
    switch (m[0] as int) {
      case _What.action:
        executor.callJS(m[1] as String, [m[2]]);
        break;
      case _What.destroy:
        executor.destroy();
        inbox.close();
        Isolate.exit();
    }
  });
}

// quickjs-wrapper 2.4.0 内置的 console polyfill（libquickjs-android-wrapper.so 中的 console.js），逐字保留，
// 使脚本日志格式与原版一致。其中的 `stdout` 在下面绑定到原生日志输出。
const _consoleScript = r'''
{
    const LINE = "\n"
    const TAB = "  "
    const SPACE = " "

    function format(value, opt) {
        const defaultOpt = {
            maxStringLength: 10000,
            depth: 2,
            maxArrayLength: 100,
            seen: [],
            reduceStringLength: 100
        }
        if (!opt) {
            opt = defaultOpt
        } else {
            opt = Object.assign(defaultOpt, opt)
        }

        return formatValue(value, opt, 0)
    }

    function formatValue(value, opt, recurseTimes) {
        if (typeof value !== 'object' && typeof value !== 'function') {
            return formatPrimitive(value, opt)
        }

        if (value === null) {
            return 'null'
        }

        if (typeof value === 'function') {
            return formatFunction(value)
        }

        if (typeof value === 'object') {
            if (opt.seen.includes(value)) {
                let index = 1
                if (opt.circular === undefined) {
                    opt.circular = new Map()
                    opt.circular.set(value, index)
                } else {
                    index = opt.circular.get(value)
                    if (index === undefined) {
                        index = opt.circular.size + 1
                        opt.circular.set(value, index)
                    }
                }

                return `[Circular *${index}]`
            }

            if (opt.depth !== null && ((recurseTimes - 1) === opt.depth)) {
                if (value instanceof Array) {
                    return '[Array]'
                }
                return '[Object]'
            }

            recurseTimes++
            opt.seen.push(value)
            const string = formatObject(value, opt, recurseTimes)
            opt.seen.pop()
            return string
        }
    }

    function formatObject(value, opt, recurseTimes) {
        if (value instanceof RegExp) {
            return `${value.toString()}`
        }

        if (value instanceof Error) {
            return `${value.toString()}`
        }

        if (value instanceof Promise) {
            if (typeof getPromiseState !== "undefined") {
                const { result, state} = getPromiseState(value)
                if (state === 'fulfilled') {
                    return `Promise { ${formatValue(result, opt, recurseTimes)} }`
                } else if (state === 'rejected'){
                    return `Promise { <rejected> ${formatValue(result, opt, recurseTimes)} }`
                } else if (state === 'pending'){
                    return `Promise { <pending> }`
                }
            } else {
                return `Promise {${formatValue(value, opt, recurseTimes)}}`
            }
        }

        if (value instanceof Array) {
            return formatArray(value, opt, recurseTimes)
        }

        if (value instanceof Float64Array) {
            return `Float64Array(1) [ ${value} ]`
        }

        if (value instanceof BigInt64Array) {
            return `BigInt64Array(1) [ ${value}n ]`
        }

        if (value instanceof Map) {
            return formatMap(value, opt, recurseTimes)
        }

        return formatProperty(value, opt, recurseTimes)
    }

    function formatProperty(value, opt, recurseTimes) {
        let string = ''
        string += '{'
        const keys = Object.keys(value)
        const length = keys.length
        for (let i = 0; i < length; i++) {
            if (i === 0) {
                string += SPACE
            }
            string += LINE
            string += TAB.repeat(recurseTimes)

            const key = keys[i]
            string += `${key}: `
            string += formatValue(value[key], opt, recurseTimes)
            if (i < length -1) {
                string += ','
            }
            string += SPACE
        }

        string += LINE
        string += TAB.repeat(recurseTimes - 1)
        string += '}'

        if (string.length < opt.reduceStringLength) {
            string = string.replaceAll(LINE, "").replaceAll(TAB, "")
        }

        return string
    }

    function formatMap(value, opt, recurseTimes) {
        let string = `Map(${value.size}) `
        string += '{'
        let isEmpty = true
        value.forEach((v, k, map) => {
            isEmpty = false
            string += ` ${format(k, opt, recurseTimes)} => ${format(v, opt, recurseTimes)}`
            string += ','
        })

        if (!isEmpty) {
            string = string.substr(0, string.length -1) + ' '
        }

        string += '}'
        return string
    }

    function formatArray(value, opt, recurseTimes) {
        let string = '['
        value.forEach((item, index, array) => {
            if (index === 0) {
                string += ' '
            }
            string += formatValue(item, opt, recurseTimes)
            if (index === opt.maxArrayLength - 1) {
                string += `... ${array.length - opt.maxArrayLength} more item${array.length - opt.maxArrayLength > 1 ? 's' : ''}`
            } else if (index !== array.length - 1) {
                string += ','
            }
            string += ' '
        })
        string += ']'
        return string
    }

    function formatFunction(value) {
        let type = 'Function'

        if (value.constructor.name === 'AsyncFunction') {
            type = 'AsyncFunction'
        }

        if (value.constructor.name === 'GeneratorFunction') {
            type = 'GeneratorFunction'
        }

        if (value.constructor.name === 'AsyncGeneratorFunction') {
            type = 'AsyncGeneratorFunction'
        }

        let fn = `${value.name ? `: ${value.name}` : ' (anonymous)'}`
        return `[${type + fn}]`
    }

    function formatPrimitive(value, opt) {
        const type = typeof value
        switch (type) {
            case "string":
                return formatString(value, opt)
            case "number":
                return Object.is(value, -0) ? '-0' : `${value}`
            case "bigint":
                return `${String(value)}n`
            case "boolean":
                return `${value}`
            case "undefined":
                return "undefined"
            case "symbol":
                return `${value.toString()}`
            default:
                return value.toString
        }
    }

    function formatString(value, opt) {
        let trailer = ''
        if (opt.maxStringLength && value.length > opt.maxStringLength) {
            const remaining = value.length - opt.maxStringLength
            value = value.slice(0, opt.maxStringLength)
            trailer = `... ${remaining} more character${remaining > 1 ? 's' : ''}`
        }

        return `'${value}'${trailer}`
    }

    globalThis.format = format
}
{
    globalThis.console = {
        stdout: function (level, msg) {
            throw new Error("When invoke console stuff, you should be set a stdout of platform to console.stdout.")
        },
        log: function (...args) {
            this.print("log", ...args)
        },
        debug: function(...args) {
            this.print("debug", ...args)
        },
        info: function (...args) {
            this.print("info", ...args)
        },
        warn: function (...args) {
            this.print("warn", ...args)
        },
        error: function (...args) {
            this.print("error", ...args)
        },
        print: function (level, ...args) {
            let msg = ''
            args.forEach((value, index) => {
                if (index > 0) {
                    msg += ", "
                }

                msg += globalThis.format(value)
            })

            this.stdout(level, msg)
        }
    }
}
''';

String _errorMessage(Object? error) {
  if (error is JSError) {
    final stack = error.stack.trim();
    return stack.isEmpty ? error.message : '${error.message}\n$stack';
  }
  return error.toString();
}

// 移植自原版 Android QuickJS.java 封装：创建运行环境、注入原生函数、执行脚本与调用脚本入口。
// 每次运行生成随机 key，脚本调用原生入口时必须带上它，防止其他代码冒用。
class _QuickJS {
  _QuickJS(this._toMain);
  final SendPort _toMain;
  late final String _key = _uuid();
  QuickJsRuntime2? _runtime;
  JSInvokable? _nativeEntry;
  final _timers = <Timer>{};
  bool _inited = false;

  static String _uuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  void _post(List message) => _toMain.send(message);

  void _sendLog(String type, String log) => _post([_What.log, type, log]);

  void _setGlobal(String name, Function fn) {
    final setter =
        _runtime!.evaluate('(key, val) => { globalThis[key] = val; }').rawResult
            as JSInvokable;
    try {
      setter.invoke([name, fn]);
    } finally {
      setter.free();
    }
  }

  // 执行上一次进入引擎时排队的 Promise 回调；quickjs-wrapper 在每次 evaluate / call 之后都会这样做。
  void _drainJobs() => _runtime?.executePendingJob();

  // 注入预加载脚本依赖的原生函数：编码、哈希、加解密、压缩与定时器。工具函数出错时返回空串，不抛给脚本。
  void _createEnvObj() {
    _setGlobal('__muselo_native_call__', ([a0, a1, a2, a3, a4, a5, a6, a7]) {
      if (_key == a0) _callNative(a1 as String?, a2 as String?);
      return null;
    });
    _setGlobal('__muselo_native_call__utils_str2b64', ([a0, a1, a2, a3]) {
      try {
        return base64.encode(utf8.encode(a0 as String));
      } catch (_) {
        return '';
      }
    });
    _setGlobal('__muselo_native_call__utils_b642buf', ([a0, a1, a2, a3]) {
      try {
        final bytes = b64Decode(a0 as String);
        return '[${Int8List.view(bytes.buffer, bytes.offsetInBytes, bytes.length).join(',')}]';
      } catch (_) {
        return '';
      }
    });
    _setGlobal('__muselo_native_call__utils_str2md5', ([a0, a1, a2, a3]) {
      try {
        final str = Uri.decodeQueryComponent(a0 as String);
        return c.md5.convert(utf8.encode(str)).toString();
      } catch (_) {
        return '';
      }
    });
    _setGlobal('__muselo_native_call__utils_aes_encrypt', ([a0, a1, a2, a3]) {
      try {
        return aesEncryptSync(a0 as String, a1 as String, a2 as String, a3 as String);
      } catch (_) {
        return '';
      }
    });
    _setGlobal('__muselo_native_call__utils_rsa_encrypt', ([a0, a1, a2, a3]) {
      try {
        return rsaEncryptSync(a0 as String, a1 as String, a2 as String);
      } catch (_) {
        return '';
      }
    });
    _setGlobal('__muselo_native_call__utils_inflate', ([a0, a1, a2, a3]) {
      try {
        return base64.encode(scriptInflate(b64Decode(a0 as String), a1 is String ? a1 : 'zlib'));
      } catch (_) {
        return '';
      }
    });
    _setGlobal('__muselo_native_call__utils_deflate', ([a0, a1, a2, a3]) {
      try {
        final data = b64Decode(a0 as String);
        final mode = a1 is String ? a1 : 'zlib';
        final out = mode == 'gzip' ? GZipCodec().encode(data) : ZLibCodec(raw: mode == 'raw').encode(data);
        return base64.encode(out);
      } catch (_) {
        return '';
      }
    });
    _setGlobal('__muselo_native_call__set_timeout', ([a0, a1, a2, a3]) {
      final id = a0;
      final delay = a1 as int;
      late final Timer timer;
      timer = Timer(Duration(milliseconds: delay < 0 ? 0 : delay), () {
        _timers.remove(timer);
        callJS('__set_timeout__', [id]);
      });
      _timers.add(timer);
      return null;
    });
  }

  // 创建运行环境：console → 原生函数 → 预加载脚本 → muselo_setup。没有预加载脚本时返回 false。
  bool _createJSEnv(Map<String, dynamic> info, String? preloadScript) {
    _runtime?.dispose();
    _nativeEntry = null;
    final runtime = _runtime = QuickJsRuntime2();
    final consoleResult = runtime.evaluate(_consoleScript);
    if (consoleResult.isError) return false;
    final setter =
        runtime.evaluate('(f) => { globalThis.console.stdout = f }').rawResult
            as JSInvokable;
    setter.invoke([
      ([level, msg, a2, a3]) {
        final text = msg?.toString() ?? 'null';
        switch (level) {
          case 'info':
          case 'warn':
          case 'error':
            _sendLog(level as String, text);
          default:
            _sendLog('log', text);
        }
        return null;
      },
    ]);
    setter.free();
    if (preloadScript == null) return false;
    _createEnvObj();
    final preload = runtime.evaluate(preloadScript, name: 'user-api-preload.js');
    if (preload.isError) throw preload.rawResult ?? preload.stringResult;
    _drainJobs();
    final setup = runtime.evaluate('globalThis.muselo_setup').rawResult as JSInvokable;
    try {
      String str(String key, String def) {
        final value = info[key];
        return value is String ? value : def;
      }
      setup.invoke([
        _key,
        str('id', ''),
        str('name', 'Unknown'),
        str('description', ''),
        str('version', ''),
        str('author', ''),
        str('homepage', ''),
        str('script', ''),
      ]);
    } finally {
      setup.free();
    }
    _drainJobs();
    return true;
  }

  // 脚本发往原生的动作；init 只上报第一次。
  void _callNative(String? action, String? data) {
    if (action == 'init') {
      if (_inited) return;
      _inited = true;
    }
    _post([_What.action, action, data]);
  }

  /// 创建环境并执行脚本；成功返回空串，失败返回错误信息。已上报过 init 时，之后的失败不再作为初始化错误返回。
  String loadScript(Map<String, dynamic> info, String? preloadScript) {
    final script = info['script'] is String ? info['script'] as String : '';
    final bool created;
    try {
      created = _createJSEnv(info, preloadScript);
    } catch (error) {
      if (_inited) return '';
      _inited = true;
      return _errorMessage(error);
    }
    if (!created) return 'create JavaScript Env failed';
    final result = _runtime!.evaluate(script);
    if (!result.isError) {
      _drainJobs();
      return '';
    }
    try {
      callJS('__run_error__', const []);
    } catch (_) {}
    if (_inited) return '';
    _inited = true;
    return _errorMessage(result.rawResult ?? result.stringResult);
  }

  /// 调用脚本入口 `__muselo_native__`。出错时记录日志（截断到 1024 字符），若尚未 init 则按初始化失败上报。
  Object? callJS(String action, List args) {
    try {
      final runtime = _runtime;
      if (runtime == null) throw JSError('InternalError: JSValue released');
      final entry = _nativeEntry ??=
          runtime.evaluate('globalThis.__muselo_native__').rawResult as JSInvokable;
      final ret = entry.invoke([_key, action, ...args]);
      _drainJobs();
      return ret;
    } catch (error) {
      var msg = error is JSError ? _errorMessage(error) : error.toString();
      if (msg.length > 1024) msg = '${msg.substring(0, 1024)}...';
      _post([_What.log, 'error', 'Call script error: $msg']);
      if (!_inited) {
        _post([_What.initFailed, msg]);
        _inited = true;
      }
      return null;
    }
  }

  void destroy() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    final entry = _nativeEntry;
    _nativeEntry = null;
    entry?.free();
    _runtime?.dispose();
    _runtime = null;
  }
}


/// 供自定义源脚本使用的解压；[mode] 为 `zlib`、`raw` 或 `gzip`。行为与 pako 的 `finishFlush: Z_SYNC_FLUSH` 一致，
/// 容忍尾部不完整的压缩流（部分平台的歌词数据就是这样）。完全解不出数据时抛 [FormatException]。
List<int> scriptInflate(List<int> data, String mode) {
  final filter = RawZLibFilter.inflateFilter(windowBits: mode == 'gzip' ? 31 : 15, raw: mode == 'raw', gzip: mode == 'gzip');
  filter.process(data, 0, data.length);
  final out = BytesBuilder(copy: false);
  while (true) {
    final chunk = filter.processed(flush: true, end: false);
    if (chunk == null || chunk.isEmpty) break;
    out.add(chunk);
  }
  final result = out.takeBytes();
  if (result.isEmpty && data.isNotEmpty) throw const FormatException('inflate failed');
  return result;
}
