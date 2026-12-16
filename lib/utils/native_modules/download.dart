import 'package:flutter/services.dart';

const _channel = MethodChannel('com.muselo.app/download');
final _progress = <int, void Function(int, int)>{};
var _nextId = 0;
var _listening = false;

class NativeDownload {
  final Future<int> promise;
  final void Function() cancel;
  NativeDownload(this.promise, this.cancel);
}

NativeDownload downloadFile(
  String url,
  String path, {
  required Map<String, String> headers,
  required int connectionTimeout,
  required int readTimeout,
  void Function(int received, int total)? onProgress,
}) {
  if (!_listening) {
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'downloadProgress') return;
      final args = call.arguments as Map;
      _progress[args['jobId']]?.call(
        (args['bytesWritten'] as num).toInt(),
        (args['contentLength'] as num).toInt(),
      );
    });
  }
  final id = ++_nextId;
  if (onProgress != null) _progress[id] = onProgress;
  final promise = _channel
      .invokeMethod<int>('downloadFile', {
        'jobId': id,
        'fromUrl': url,
        'toFile': path.startsWith('file://') ? path.substring(7) : path,
        'headers': headers,
        'connectionTimeout': connectionTimeout == 0 ? 5000 : connectionTimeout,
        'readTimeout': readTimeout == 0 ? 15000 : readTimeout,
        'hasProgressCallback': onProgress != null,
      })
      .then((status) => status!)
      .whenComplete(() => _progress.remove(id));
  return NativeDownload(promise, () {
    _channel
        .invokeMethod<void>('stopDownload', {'jobId': id})
        .catchError((Object _) {});
  });
}
