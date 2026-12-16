import 'legacy_undefined.dart';

/// An Error created by the original JS module, with readable message/name.
/// Keep Dart's Exception display for existing app error presenters; wire
/// protocols read the fields and never obtain a message from that display.
class LegacyError implements Exception, LegacyPropertyObject {
  const LegacyError(this.message, {this.name = 'Error'});
  final String message;
  final String name;

  @override
  dynamic readProperty(String key) => switch (key) {
    'message' => message,
    'name' => name,
    _ => legacyUndefined,
  };

  @override
  String toString() => 'Exception: $message';
}
