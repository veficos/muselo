import 'dart:async';
import 'dart:ffi' show DynamicLibrary;

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/native_modules/user_api_engine.dart';

/// 真实 QuickJS 引擎：拼接出来的长字符串（rope）传给原生函数时要先拍平，
/// 否则超过 8192 字符的 base64 到 Dart 侧是空串（deflate / inflate / aesEncrypt 等失败）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 需要已构建的 QuickJS 原生库（如 LD_LIBRARY_PATH=build/linux/x64/debug/bundle/lib），找不到时跳过。
  var hasEngine = true;
  try {
    DynamicLibrary.open('libquickjs_c_bridge_plugin.so');
  } catch (_) {
    hasEngine = false;
  }

  test('native calls receive long concatenated strings intact', skip: hasEngine ? false : 'QuickJS native library not found', () async {
    final logs = <String>[];
    final done = Completer<void>();
    final engine = UserApiEngine((event) {
      if (event['action'] == 'log') {
        final log = (event['log']?.toString() ?? '').replaceAll("'", '');
        logs.add(log);
        if (log.startsWith('ROPE_RESULT') && !done.isCompleted) done.complete();
      }
    });
    engine.loadScript({
      'id': 'rope_test',
      'name': 'rope test',
      'script': '''
        const { zlib } = globalThis.muselo.utils
        let s = ''
        for (let i = 0; i < 20000; i++) s += String.fromCharCode(97 + ((i * 7919) % 26))
        const bytes = new Uint8Array(s.length)
        for (let i = 0; i < s.length; i++) bytes[i] = s.charCodeAt(i)
        try {
          const packed = zlib.deflate(bytes)
          const back = zlib.inflate(packed)
          let same = back.length === bytes.length
          for (let i = 0; same && i < bytes.length; i++) same = back[i] === bytes[i]
          console.log('ROPE_RESULT ' + (same ? 'ok' : 'mismatch ' + back.length))
        } catch (e) {
          console.log('ROPE_RESULT error ' + e.message)
        }
      ''',
    });
    await done.future.timeout(const Duration(seconds: 30));
    engine.destroy();
    expect(logs.firstWhere((l) => l.startsWith('ROPE_RESULT')), 'ROPE_RESULT ok');
  });
}
