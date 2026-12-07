import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:mailflow/utils/date_helpers.dart';
import 'package:mailflow/utils/pdf_parser.dart';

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

  test('PdfParser supports CSV and TXT files and deduplicates extracted emails', () async {
    expect(PdfParser.supportedExtensions, containsAll(['pdf', 'csv', 'txt']));
    final csvBytes = Uint8List.fromList(utf8.encode('name,email\nA,Alice@Test.com\nB,bob@test.com\nC,alice@test.com\n'));
    final txtBytes = Uint8List.fromList(utf8.encode('Contact: HR@Example.org and info@example.org'));
    expect(await PdfParser.extractEmailsFromFile(name: 'contacts.csv', bytes: csvBytes), ['alice@test.com', 'bob@test.com']);
    expect(await PdfParser.extractEmailsFromFile(name: 'notes.txt', bytes: txtBytes), ['hr@example.org', 'info@example.org']);
  });
}
