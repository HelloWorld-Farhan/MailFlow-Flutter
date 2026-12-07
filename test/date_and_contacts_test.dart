import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mailflow/theme/app_theme.dart';
import 'package:mailflow/utils/date_helpers.dart';
import 'package:mailflow/utils/pdf_parser.dart';
import 'package:mailflow/widgets/glass_widgets.dart';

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

  testWidgets('showModernCalendarDialog picks a date and clears cleanly', (tester) async {
    CalendarFilterResult? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  picked = await showModernCalendarDialog(
                    context: context,
                    initialDate: DateTime(2026, 12, 7),
                    highlightedDmyDates: const {'07/12/2026', '15/12/2026'},
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('December 2026'), findsOneWidget);
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.cleared, isFalse);
    expect(picked!.formattedDmy, '15/12/2026');

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.cleared, isTrue);
  });
}
