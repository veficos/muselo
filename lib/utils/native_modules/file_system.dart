import 'dart:async';
import 'package:flutter/services.dart';

// Android 原生文件系统通道：普通路径与 content:// URI 的读写（fileSystem），以及 SAF 授权与文档选择（scopedFileSystem）。
// 一般通过 utils/fs.dart 间接使用。

const _channel = MethodChannel('com.muselo.app/fileSystem');
const _scoped = MethodChannel('com.muselo.app/scopedFileSystem');

Future<Map<String, dynamic>> stat(String path) async => Map<String, dynamic>.from(
    (await _channel.invokeMethod<Map>('stat', {'path': path}))!);
Future<List<Map<String, dynamic>>> readDir(String path) async =>
    ((await _channel.invokeMethod<List>('readDir', {'path': path}))!)
        .map((v) => Map<String, dynamic>.from(v as Map)).toList();
Future<Uint8List> readBytes(String path) async =>
    (await _channel.invokeMethod<Uint8List>('readBytes', {'path': path}))!;
Future<void> writeBytes(String path, Uint8List bytes, {bool append = false}) =>
    _channel.invokeMethod('writeBytes', {'path': path, 'bytes': bytes, 'append': append});
Future<void> unlink(String path) => _channel.invokeMethod('unlink', {'path': path});
Future<void> mkdir(String path) => _channel.invokeMethod('mkdir', {'path': path});
Future<void> rename(String path, String name) => _channel.invokeMethod('rename', {'path': path, 'name': name});
Future<bool> exists(String path) async => (await _channel.invokeMethod<bool>('exists', {'path': path}))!;
Future<void> copy(String from, String to, {bool move = false}) =>
    _channel.invokeMethod(move ? 'move' : 'copy', {'from': from, 'to': to});
Future<List<dynamic>> getExternalStoragePaths() async =>
    (await _channel.invokeMethod<List>('getExternalStoragePaths'))!;
/// 已持久授权的 SAF 文件夹 URI。
Future<List<String>> getManagedFolders() async =>
    ((await _scoped.invokeMethod<List>('getPersistedUriPermissions', []))!).cast<String>();
/// 释放文件夹的持久授权（不等待结果）。
void removeManagedFolder(String path) {
  unawaited(_scoped.invokeMethod<void>('releasePersistableUriPermission', [path]));
}
/// 打开系统文件夹选择器；[persist] 为 true 时持久保留授权。取消返回 null。
Future<Map<String, dynamic>?> selectManagedFolder(bool persist) async {
  final result = await _scoped.invokeMethod<Map>('openDocumentTree', [persist]);
  return result == null ? null : Map<String, dynamic>.from(result);
}
/// 打开系统文件选择器并把文件复制到 options['toPath']；取消返回 null。
Future<Map<String, dynamic>?> openDocument(Map<String, dynamic> options) async {
  final result = await _scoped.invokeMethod<Map>('openDocument', [options]);
  return result == null ? null : Map<String, dynamic>.from(result);
}
/// Android 系统「另存为」：用户选好位置后写入 [bytes]，返回文档 URI；取消时为 null。
Future<String?> createDocument(String name, String mimeType, Uint8List bytes) =>
    _scoped.invokeMethod<String>('createDocument', [name, mimeType, bytes]);
