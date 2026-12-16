import 'package:flutter/services.dart';

const _channel = MethodChannel('com.muselo.app/locale');

/// Hermes String.toLowerCase uses Android's non-locale Java conversion.
/// Code units preserve lone surrogates that the channel's UTF-8 strings cannot.
Future<List<String>> lowerCase(List<String> values) async {
  final result = (await _channel.invokeMethod<List>('lowercase', {
    'values': values.map((value) => value.codeUnits).toList(),
  }))!;
  return result
      .map((units) => String.fromCharCodes((units as List).cast<int>()))
      .toList();
}

/// Unicode availability and simple lowercase mappings from Android's database.
Future<Map<String, dynamic>> casingData(
  List<int> points,
  List<int> lowercasePoints,
) async => (await _channel.invokeMapMethod<String, dynamic>('casingData', {
  'points': points,
  'lowercasePoints': lowercasePoints,
}))!;

/// Platform ICU collation, matching the user's language rather than UTF-16 order.
Future<List<int>> sortOrder(
  List<String?> values, {
  String? locale,
  bool descending = false,
  bool preserveCodeUnits = false,
}) async => ((await _channel.invokeMethod<List>('sort', {
  if (preserveCodeUnits)
    'codeUnits': values.map((value) => value?.codeUnits).toList()
  else
    'values': values,
  'locale': locale?.replaceAll('_', '-'),
  'descending': descending,
}))!).cast<int>();
