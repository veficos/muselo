import 'dart:io';
import 'combining_class.dart';
import 'casing_characters.dart';
import 'native_modules/locale.dart' as native;

Set<int> _undefinedCaseCodePoints = {};
Map<int, String> _platformLowercase = {};
Future<void>? _initializing;

/// New Unicode marks are starters to old Android's Java/ICU lowercasing.
/// Query their availability and mappings once before loading rules; matching remains sync.
Future<void> initStringCase() => _initializing ??= () async {
  if (Platform.isAndroid) {
    final data = await native.casingData(
      casingContextCodePoints.toList(),
      lowercaseCodePoints,
    );
    _undefinedCaseCodePoints = (data['undefined'] as List).cast<int>().toSet();
    _platformLowercase = (data['lowercase'] as Map).cast<int, String>();
  }
}();

int _combiningClass(int point) =>
    _undefinedCaseCodePoints.contains(point) ? 0 : casingCombiningClass(point);

final _cased = RegExp(r'\p{Cased}', unicode: true);
final _caseIgnorable = RegExp(r'\p{Case_Ignorable}', unicode: true);

/// Unicode SpecialCasing lower mappings, including contextual tr/az/lt rules.
/// [language] comes from the system locale, not the selected UI translation.
String localeLowerCase(String text, String language) {
  final turkic = language == 'tr' || language == 'az';
  final lithuanian = language == 'lt';
  final chars = text.runes.map(String.fromCharCode).toList();
  final points = text.runes.toList();
  final result = StringBuffer();
  bool beforeDot(int index) {
    for (var i = index + 1; i < points.length; i++) {
      if (points[i] == 0x307) return true;
      final ccc = _combiningClass(points[i]);
      if (ccc == 0 || ccc == 230) return false;
    }
    return false;
  }

  bool afterI(int index) {
    for (var i = index - 1; i >= 0; i--) {
      if (points[i] == 0x49) return true;
      final ccc = _combiningClass(points[i]);
      if (ccc == 0 || ccc == 230) return false;
    }
    return false;
  }

  bool moreAbove(int index) {
    for (var i = index + 1; i < points.length; i++) {
      final ccc = _combiningClass(points[i]);
      if (ccc == 230) return true;
      if (ccc == 0) return false;
    }
    return false;
  }

  for (var i = 0; i < chars.length; i++) {
    final char = chars[i];
    if (turkic && char == 'I') {
      result.write(beforeDot(i) ? 'i' : '\u0131');
    } else if (turkic && char == '\u0307' && afterI(i)) {
      continue;
    } else if (lithuanian &&
        (char == 'I' || char == 'J' || char == '\u012E') &&
        moreAbove(i)) {
      result.write('${char.toLowerCase()}\u0307');
    } else if (lithuanian &&
        (char == '\u00CC' || char == '\u00CD' || char == '\u0128')) {
      result.write(
        'i\u0307${char == '\u00CC'
            ? '\u0300'
            : char == '\u00CD'
            ? '\u0301'
            : '\u0303'}',
      );
    } else if (char == '\u0130') {
      result.write(turkic ? 'i' : 'i\u0307');
    } else if (char == '\u03A3') {
      var before = i - 1;
      while (before >= 0 &&
          !_undefinedCaseCodePoints.contains(points[before]) &&
          _caseIgnorable.hasMatch(chars[before])) {
        before--;
      }
      var after = i + 1;
      while (after < chars.length &&
          !_undefinedCaseCodePoints.contains(points[after]) &&
          _caseIgnorable.hasMatch(chars[after])) {
        after++;
      }
      final isFinal =
          before >= 0 &&
          !_undefinedCaseCodePoints.contains(points[before]) &&
          _cased.hasMatch(chars[before]) &&
          (after == chars.length ||
              _undefinedCaseCodePoints.contains(points[after]) ||
              !_cased.hasMatch(chars[after]));
      result.write(isFinal ? '\u03C2' : '\u03C3');
    } else {
      result.write(_platformLowercase[points[i]] ?? char.toLowerCase());
    }
  }
  return result.toString();
}
