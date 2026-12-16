import 'package:sqflite/sqflite.dart' show DatabaseException;

import '../utils/legacy_undefined.dart';

/// Preserve the original AsyncStorage rejection's `message` property without
/// losing the SQLite exception type, result code, or diagnostic SQL.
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

/// AsyncStorage returns one Error for reads and removeItem, but rejects with
/// Error[] for multiSet/multiRemove. The latter has no `message` property.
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
