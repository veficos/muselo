import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import '../../../utils/legacy_string.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_undefined.dart';

/// Each blob holds its collector token, as in RN's __collector HostObject.
/// Dart GC is event driven and is not claimed to reproduce Hermes GC timing.
class _Collector {}
typedef AttachBlobCollector = void Function(Object target, void Function() collect);
final _finalizer = Finalizer<void Function()>((collect) => collect());
void _attach(Object target, void Function() collect) => _finalizer.attach(target, collect);
final _random = Random();
String _uuid() => 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replaceAllMapped(RegExp('[xy]'), (m) {
  final value = (_random.nextDouble() * 16).floor();
  return (m[0] == 'x' ? value : (value & 3) | 8).toRadixString(16);
});

class ScriptBlobManager {
  ScriptBlobManager({BinaryMessenger? messenger, this.attachCollector = _attach,
    this.createId = _uuid, int Function()? now})
      : channel = MethodChannel('com.muselo.app/scriptNetworking', const StandardMethodCodec(), messenger),
        now = now ?? (() => DateTime.now().millisecondsSinceEpoch);
  final MethodChannel channel;
  final AttachBlobCollector attachCollector;
  final String Function() createId;
  final int Function() now;
  final _references = <String, int>{};
  final _generations = <String, Object>{};

  ScriptBlob fromOptions(Map<String, dynamic> options) {
    final data = Map<String, dynamic>.of(options);
    final id = data['blobId'] as String;
    final generation = _generations.putIfAbsent(id, Object.new);
    _references[id] = (_references[id] ?? 0) + 1;
    final token = _Collector();
    final channel = this.channel;
    final references = _references;
    final generations = _generations;
    final target = WeakReference(token);
    attachCollector(token, () {
      final current = generations[id];
      if (current != null && !identical(current, generation)) return;
      if (target.target == null) {
        references.remove(id);
        generations.remove(id);
      }
      unawaited(channel.invokeMethod<void>('collectBlob', [id]).catchError((Object _) {}));
    });
    return ScriptBlob._(this, data, token);
  }

  ScriptBlob createFromParts(List<dynamic> parts, [dynamic options = legacyUndefined]) {
    final id = createId();
    final items = <Map<String, dynamic>>[];
    num size = 0;
    for (final part in parts) {
      if (part is ScriptBlob) {
        items.add({'type':'blob','data':part.nativeData});
        size += part.size;
      } else {
        String text;
        if (part is ByteBuffer) {
          text = base64Encode(part.asUint8List());
        } else if (part is TypedData) {
          final values = part is List ? part as List : const [];
          text = base64Encode([for (final value in values)
            (value is num && value.isFinite ? value.truncate() : 0) & 255]);
        } else {
          text = legacyString(part);
        }
        legacyEncodeURIComponent(text);
        size += utf8.encode(text).length;
        items.add({'type':'string','data':text});
      }
    }
    unawaited(channel.invokeMethod<void>('createFromParts', [items, id]));
    return fromOptions({
      'blobId':id,'offset':0,'size':size,
      'type':legacyTruthy(options) ? legacyProperty(options, 'type') : '',
      'lastModified':legacyTruthy(options) ? legacyProperty(options, 'lastModified') : now(),
    });
  }

  void release(String id) {
    final count = _references[id];
    if (count != null) {
      if (count <= 1) { _references.remove(id); _generations.remove(id); } else { _references[id] = count - 1; }
    }
    if (_references.containsKey(id)) return;
    unawaited(channel.invokeMethod<void>('releaseBlob', [id]));
  }
}

class ScriptBlob {
  ScriptBlob._(this.manager, this._data, this._collector);
  final ScriptBlobManager manager;
  Map<String, dynamic>? _data;
  /// Strong reference that keeps the collector token alive until [close].
  // ignore: unused_field
  Object? _collector;
  Map<String, dynamic> get data {
    final current = _data;
    if (current == null) throw StateError('Blob has been closed and is no longer available');
    return current;
  }
  Map<String, dynamic> get nativeData => {for (final e in data.entries)
    if (e.value is! LegacyUndefined) e.key:e.value};
  num get size => data['size'] as num;
  dynamic get type {
    final value = legacyProperty(data, 'type');
    return legacyTruthy(value) ? value : '';
  }
  void close() { manager.release(data['blobId'] as String); _data = null; _collector = null; }
  Future<String> readAsText([String? encoding = 'UTF-8']) async =>
      (await manager.channel.invokeMethod<String>('readAsText', [nativeData, encoding]))!.substring(1);
  Future<String> readAsDataURL() async =>
      (await manager.channel.invokeMethod<String>('readAsDataURL', [nativeData]))!;
}
