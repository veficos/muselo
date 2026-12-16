import 'native_text.dart';

/// React Native 0.73's ReadableNativeMap sends strings through fbjni 0.5.1's
/// make_jstring(std::string), which calls the null-terminated char* overload.
/// Apply at native metadata boundaries; keep stored and editable text intact.
String nativeBridgeText(String value) {
  final end = value.indexOf('\u0000');
  return nativeText(end < 0 ? value : value.substring(0, end));
}
