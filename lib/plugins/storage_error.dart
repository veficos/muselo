import 'package:sqflite/sqflite.dart' show DatabaseException;

import '../utils/legacy_undefined.dart';

// 包装 SQLite 异常：对 legacy 属性读取暴露原 AsyncStorage 报错的 `message`，
// 同时保留 DatabaseException 类型、结果码和诊断用的 toString。
class _StorageDatabaseException extends DatabaseException
    implements LegacyPropertyObject {
  _StorageDatabaseException(this.cause, String? message, this.errorArray)
    : _legacyMessage = 'Unexpected AsyncStorage error: $message',
      super(message);

  final DatabaseException cause;
  final bool errorArray;
  final String _legacyMessage;

  @override
  Object? get result => cause.result;

  @override
  int? getResultCode() => cause.getResultCode();

  @override
  String toString() => cause.toString();

  @override
  dynamic readProperty(String key) =>
      key == 'message' && !errorArray ? _legacyMessage : legacyUndefined;
}

/// 执行一次存储操作，并把其中的 [DatabaseException] 转成与原 AsyncStorage 一致的报错形态。
///
/// AsyncStorage 的读取和 removeItem 失败时抛单个 Error，multiSet/multiRemove 则抛 Error[]，后者没有 `message`
/// 属性；批量操作需传 [errorArray] 为 true。
Future<T> legacyStorageOperation<T>(
  Future<T> Function() operation, {
  bool errorArray = false,
}) async {
  try {
    return await operation();
  } on DatabaseException catch (error, stack) {
    if (error is _StorageDatabaseException) rethrow;
    String? message;
    try {
      message = (error as dynamic).message as String?;
    } catch (_) {
      Error.throwWithStackTrace(error, stack);
    }
    Error.throwWithStackTrace(
      _StorageDatabaseException(error, message, errorArray),
      stack,
    );
  }
}
