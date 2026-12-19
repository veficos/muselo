// Date parsing and calendar arithmetic adapted from Hermes DateUtil.cpp,
// revision 644c8be78af1eae7c138fa4093fb87f0f4f8db85.
// Copyright (c) Meta Platforms, Inc. and affiliates.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
import 'legacy_string.dart';
import 'legacy_timezone.dart';

const legacyDateUndefined = Object();
const _dayMs = 86400000.0;
const _limitMs = 8640000000000000.0;
const _monthDays = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];

bool _leap(num year) => year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
double _dayFromYear(double year) =>
    365 * (year - 1970) +
    ((year - 1969) / 4).floorToDouble() -
    ((year - 1901) / 100).floorToDouble() +
    ((year - 1601) / 400).floorToDouble();

double _yearFromTime(double time) {
  var year = (time / (_dayMs * 365.2425)).floorToDouble() + 1970;
  while (_dayFromYear(year) * _dayMs > time) {
    year--;
  }
  while ((_dayFromYear(year) + (_leap(year) ? 366 : 365)) * _dayMs <= time) {
    year++;
  }
  return year;
}

double _positiveRemainder(double value, double modulus) {
  final result = value.remainder(modulus);
  return result < 0 ? result + modulus : result;
}

double _clip(num time) => !time.isFinite || time.abs() > _limitMs
    ? double.nan
    : time.truncateToDouble() + 0.0;

double _make(
  int year,
  int month,
  int day,
  int hour,
  int minute,
  int second,
  int ms,
) {
  final normalizedYear = year.toDouble() + ((month - 1) / 12).floorToDouble();
  final normalizedMonth = (month - 1) % 12;
  final days =
      ((_dayFromYear(normalizedYear) * _dayMs) / _dayMs).floorToDouble() +
      _monthDays[normalizedMonth] +
      (normalizedMonth >= 2 && _leap(normalizedYear) ? 1 : 0) +
      day -
      1;
  return days * _dayMs +
      (hour.toDouble() * 3600000 +
          minute.toDouble() * 60000 +
          second.toDouble() * 1000 +
          ms);
}

int _equivalentSeconds(double time) {
  final seconds = (time / 1000).truncate();
  final days = (seconds / 86400).floor();
  final secondsOfDay = seconds - days * 86400;
  var year = -274000;
  const baseYearDays =
      685 * 146097 + 4 * 146097 + 3 * 36524 + 17 * 1461 + 2 * 365;
  var yearDays = -baseYearDays;
  var dayOfYear = days + baseYearDays;
  for (final period in [(146097, 400), (36524, 100), (1461, 4), (365, 1)]) {
    final count = dayOfYear ~/ period.$1;
    year += count * period.$2;
    yearDays += count * period.$1;
    dayOfYear -= count * period.$1;
  }
  if (year < 1970 || year > 2037) {
    final weekDay = (yearDays + 4) % 7;
    var equivalentYear = (_leap(year) ? 2012 : 2006) + (weekDay * 12) % 28;
    equivalentYear = 2006 + (equivalentYear - 2006) % 28;
    yearDays = _dayFromYear(equivalentYear.toDouble()).toInt();
  }
  return (yearDays + dayOfYear) * 86400 + secondsOfDay;
}

double _daylightSaving(double time) {
  if (!time.isFinite || time.abs() > _limitMs) return double.nan;
  return legacyIsDaylightSaving(_equivalentSeconds(time)) ? 3600000 : 0;
}

double _utcTime(double time) {
  final standard = legacyStandardTimezoneOffset();
  return time - standard - _daylightSaving(time - standard);
}

double _localTime(double time) =>
    time + legacyStandardTimezoneOffset() + _daylightSaving(time);

/// Equivalent of new Date(value).getTime() for JSON inputs and existing dates.
/// A missing property must be passed as legacyDateUndefined, not null.
double legacyDateValue(dynamic value) {
  if (identical(value, legacyDateUndefined)) return double.nan;
  if (value is LegacyDate) return value.millisecondsSinceEpoch;
  if (value is DateTime) return _clip(value.millisecondsSinceEpoch);
  if (value is List || value is Map) value = legacyString(value);
  return value is String
      ? _clip(_Parser(value).parse())
      : _clip(legacyJsonNumber(value));
}

/// The subtraction in dateFormat2 uses Number coercion, not Date parsing.
num legacyDateNumber(dynamic value) {
  if (identical(value, legacyDateUndefined)) return double.nan;
  if (value is LegacyDate) return value.millisecondsSinceEpoch;
  if (value is DateTime) return value.millisecondsSinceEpoch;
  return legacyJsonNumber(value);
}

/// Preserves Invalid Date as a truthy object instead of merging it with ''.
class LegacyDate {
  final double millisecondsSinceEpoch;
  LegacyDate(dynamic value) : millisecondsSinceEpoch = legacyDateValue(value);


  List<num> get localFields {
    final time = _localTime(millisecondsSinceEpoch);
    if (!time.isFinite) return List<num>.filled(6, double.nan);
    final year = _yearFromTime(time), leap = _leap(year);
    final dayOfYear = (time / _dayMs).floorToDouble() - _dayFromYear(year);
    var month = 11;
    while (_monthDays[month] + (month >= 2 && leap ? 1 : 0) > dayOfYear) {
      month--;
    }
    final day =
        dayOfYear - _monthDays[month] - (month >= 2 && leap ? 1 : 0) + 1;
    return [
      year,
      month + 1,
      day,
      _positiveRemainder((time / 3600000).floorToDouble(), 24),
      _positiveRemainder((time / 60000).floorToDouble(), 60),
      _positiveRemainder((time / 1000).floorToDouble(), 60),
    ];
  }
}

class _Parser {
  final String text;
  int position = 0;
  _Parser(this.text);
  bool get end => position == text.length;
  int get char => end ? -1 : text.codeUnitAt(position);
  bool digit(int value) => value >= 48 && value <= 57;
  bool alpha(int value) => (value | 32) >= 97 && (value | 32) <= 122;
  bool space(int value) => value == 32 || value >= 9 && value <= 13;
  bool consume(String token) {
    if (!end && text[position] == token) {
      position++;
      return true;
    }
    return false;
  }

  int? integer([int? boundary]) {
    final stop = boundary ?? text.length, start = position;
    while (position < stop && digit(char)) {
      position++;
    }
    if (position == start) return null;
    final parsed = int.tryParse(text.substring(start, position));
    return parsed != null && parsed <= 2147483647 ? parsed : null;
  }

  void spaces({bool dash = false}) {
    var first = true;
    while (!end && (space(char) || dash && first && char == 45)) {
      position++;
      first = false;
    }
  }

  String? word(int length, {bool skip = false}) {
    if (position + length > text.length) return null;
    final token = text.substring(position, position + length);
    if (skip) {
      while (!end && !space(char) && char != 45) {
        position++;
      }
    } else {
      position += length;
    }
    return token;
  }

  double parse() {
    final iso = parseIso();
    if (!iso.isNaN) return iso;
    position = 0;
    return parseEs();
  }

  double parseIso() {
    var sign = 1;
    if (consume('+')) {
      sign = 1;
    } else if (consume('-')) {
      sign = -1;
    }
    final scannedYear = integer();
    if (scannedYear == null) return double.nan;
    final year = scannedYear * sign;
    var month = 1,
        day = 1,
        hour = 0,
        minute = 0,
        second = 0,
        ms = 0,
        zoneHour = 0,
        zoneMinute = 0;
    if (consume('-')) {
      final scanned = integer();
      if (scanned == null) return double.nan;
      month = scanned;
      if (consume('-')) {
        final scanned = integer();
        if (scanned == null) return double.nan;
        day = scanned;
      }
    }
    if (consume('T') || consume(' ')) {
      final scannedHour = integer();
      if (scannedHour == null || !consume(':')) return double.nan;
      hour = scannedHour;
      final scannedMinute = integer();
      if (scannedMinute == null) return double.nan;
      minute = scannedMinute;
      if (consume(':')) {
        final scanned = integer();
        if (scanned == null) return double.nan;
        second = scanned;
        if (consume('.')) {
          if (!digit(char)) return double.nan;
          var place = 100;
          while (digit(char)) {
            ms += place * (char - 48);
            place ~/= 10;
            position++;
          }
        }
      }
      if (end) {
        return _utcTime(_make(year, month, day, hour, minute, second, ms));
      }
      if (consume('Z')) {
        zoneHour = 0;
        zoneMinute = 0;
      } else {
        if (consume('+')) {
          sign = 1;
        } else if (consume('-')) {
          sign = -1;
        } else {
          return double.nan;
        }
        if (position + 2 > text.length) return double.nan;
        final scannedHour = integer(position + 2);
        if (scannedHour == null) return double.nan;
        zoneHour = scannedHour * sign;
        consume(':');
        if (position + 2 > text.length) return double.nan;
        final scannedMinute = integer(position + 2);
        if (scannedMinute == null) return double.nan;
        zoneMinute = scannedMinute * sign;
      }
    }
    if (!end) return double.nan;
    return _make(
      year,
      month,
      day,
      (hour - zoneHour).toSigned(32),
      (minute - zoneMinute).toSigned(32),
      second,
      ms,
    );
  }

  double parseEs() {
    const weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const zones = {
      'GMT': 0,
      'EDT': -4,
      'EST': -5,
      'CDT': -5,
      'CST': -6,
      'MDT': -6,
      'MST': -7,
      'PDT': -7,
      'PST': -8,
    };
    if (!weekdays.contains(word(3))) return double.nan;
    var month = 1,
        day = 1,
        hour = 0,
        minute = 0,
        second = 0,
        zoneHour = 0,
        zoneMinute = 0;
    while (!end) {
      if (digit(char)) {
        day = integer() ?? day;
        spaces(dash: true);
        final token = word(3, skip: true), index = months.indexOf(token ?? '');
        if (index < 0) return double.nan;
        month = index + 1;
        break;
      }
      if (alpha(char)) {
        final token = word(3, skip: true);
        if (token == null) return double.nan;
        final index = months.indexOf(token);
        if (index >= 0) {
          month = index + 1;
          spaces(dash: true);
          final scanned = integer();
          if (scanned == null) return double.nan;
          day = scanned;
          break;
        }
        continue;
      }
      position++;
    }
    spaces(dash: true);
    final year = integer();
    if (year == null) return double.nan;
    spaces(dash: true);
    if (!end) {
      final scannedHour = integer();
      if (scannedHour == null || !consume(':')) return double.nan;
      hour = scannedHour;
      final scannedMinute = integer();
      if (scannedMinute == null || !consume(':')) return double.nan;
      minute = scannedMinute;
      final scannedSecond = integer();
      if (scannedSecond == null) return double.nan;
      second = scannedSecond;
    }
    spaces();
    if (end) return _utcTime(_make(year, month, day, hour, minute, second, 0));
    if (char >= 65 && char <= 90) {
      final token = word(3);
      if (token == null) return double.nan;
      zoneHour = zones[token] ?? 0;
    }
    if (!end) {
      if (zoneHour != 0) return double.nan;
      var sign = 1;
      if (consume('+')) {
        sign = 1;
      } else if (consume('-')) {
        sign = -1;
      } else {
        return double.nan;
      }
      if (position + 4 > text.length) return double.nan;
      final scannedHour = integer(position + 2);
      if (scannedHour == null) return double.nan;
      zoneHour = scannedHour * sign;
      final scannedMinute = integer(position + 2);
      if (scannedMinute == null) return double.nan;
      zoneMinute = scannedMinute * sign;
      if (!end) {
        if (!consume(' ') || !consume('(')) return double.nan;
        while (!end && char != 41) {
          position++;
        }
        if (!consume(')')) return double.nan;
      }
    }
    if (!end) return double.nan;
    return _make(
      year,
      month,
      day,
      (hour - zoneHour).toSigned(32),
      (minute - zoneMinute).toSigned(32),
      second,
      0,
    );
  }
}

final _zonelessDateTime = RegExp(r'^\s*(\d{4})-(\d{1,2})-(\d{1,2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?\s*$');

/// 国内平台（酷狗、咪咕的评论时间等）返回的是不带时区的北京时间字符串，例如
/// `2026-12-19 21:30:00`。按设备本地时间解析时，不在东八区的电脑上会差出几个小时
/// （最新评论显示成「-28640 秒前」），所以这类字符串固定按 UTC+8 解析；其它值照旧。
double chinaDateValue(dynamic value) {
  if (value is String) {
    final m = _zonelessDateTime.firstMatch(value);
    if (m != null) {
      int g(int i) => int.parse(m.group(i) ?? '0');
      return DateTime.utc(g(1), g(2), g(3), g(4), g(5), g(6)).millisecondsSinceEpoch.toDouble() - 8 * 3600000;
    }
  }
  return legacyDateValue(value);
}
