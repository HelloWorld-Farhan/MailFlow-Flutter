import 'package:flutter_test/flutter_test.dart';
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
}
