import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/legacy_date.dart';

void main() {
  test('不带时区的平台时间按北京时间解析，与设备时区无关', () {
    expect(chinaDateValue('2026-12-19 21:30:00'), DateTime.utc(2026, 12, 19, 13, 30).millisecondsSinceEpoch);
    expect(chinaDateValue('2026-1-2 08:05'), DateTime.utc(2026, 1, 2, 0, 5).millisecondsSinceEpoch);
  });
  test('其它值照旧', () {
    expect(chinaDateValue(1766150000000), 1766150000000);
    expect(chinaDateValue(legacyDateUndefined).isNaN, isTrue);
  });
}
