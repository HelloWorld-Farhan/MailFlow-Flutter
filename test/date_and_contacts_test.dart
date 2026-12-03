import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mailflow/theme/app_theme.dart';
import 'package:mailflow/utils/date_helpers.dart';

void main() {
  test('DateHelpers parses both dash and slash DD-MM-YYYY dates accurately', () {
    final dashMon = DateHelpers.parseDmy('07-12-2026');
    final slashMon = DateHelpers.parseDmy('07/12/2026');
    expect(dashMon, DateTime(2026, 12, 7));
    expect(slashMon, DateTime(2026, 12, 7));
    expect(DateHelpers.weekdayName('07-12-2026'), 'Monday');
    expect(DateHelpers.isWeekendDmy('07-12-2026'), isFalse);
    expect(DateHelpers.isWeekendDmy('05-12-2026'), isTrue);
    expect(DateHelpers.isWeekendDmy('06-12-2026'), isTrue);
  });

  test('AppTheme hex parser and formatter validate custom colors', () {
    expect(AppTheme.parseHexColor('#2563EB'), const Color(0xFF2563EB));
    expect(AppTheme.parseHexColor('ff6b6b'), const Color(0xFFFF6B6B));
    expect(AppTheme.parseHexColor('not-a-color'), isNull);
    expect(AppTheme.parseHexColor('#123'), isNull);
    expect(AppTheme.formatHexColor(const Color(0xFF585CE5)), '#585CE5');
  });
}
