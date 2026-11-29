import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mailflow/models/scheduled_email.dart';
import 'package:mailflow/services/app_config.dart';
import 'package:mailflow/services/backend_service.dart';
import 'package:mailflow/services/notification_service.dart';
import 'package:mailflow/services/storage_service.dart';
import 'package:mailflow/main.dart';
import 'package:mailflow/theme/app_theme.dart';
import 'package:mailflow/widgets/glass_widgets.dart';
import 'package:mailflow/widgets/html_preview_widget.dart';
import 'package:mailflow/widgets/update_dialog.dart';
import 'package:mailflow/services/update_service.dart';
import 'package:mailflow/utils/date_helpers.dart';
import 'package:mailflow/utils/pdf_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  test('UpdateService release parser parses Android APK and Windows EXE assets', () {
    final release = ReleaseInfo.fromJson({
      'tag_name': 'v1.0.2',
      'name': 'MailFlow v1.0.2',
      'body': 'Multiplatform update release',
      'published_at': '2026-11-27T00:00:00Z',
      'assets': [
        {
          'name': 'MailFlow-Android.apk',
          'size': 25000000,
          'browser_download_url': 'https://github.com/HelloWorld-Farhan/MailFlow-Flutter/releases/download/v1.0.2/MailFlow-Android.apk',
        },
        {
          'name': 'MailFlow-Windows-Setup.exe',
          'size': 18500000,
          'browser_download_url': 'https://github.com/HelloWorld-Farhan/MailFlow-Flutter/releases/download/v1.0.2/MailFlow-Windows-Setup.exe',
        },
        {
          'name': 'MailFlow-macOS.dmg',
          'size': 22000000,
          'browser_download_url': 'https://github.com/HelloWorld-Farhan/MailFlow-Flutter/releases/download/v1.0.2/MailFlow-macOS.dmg',
        },
      ]
    });

    expect(release.version, '1.0.2');
    expect(release.apkDownloadUrl, endsWith('.apk'));
    expect(release.apkSize, 25000000);
    expect(release.windowsDownloadUrl, endsWith('.exe'));
    expect(release.windowsSize, 18500000);
    expect(release.macosDownloadUrl, endsWith('.dmg'));
    expect(release.macosSize, 22000000);

    for (final entry in <(TargetPlatform, String?, int)>[
      (TargetPlatform.windows, release.windowsDownloadUrl, 18500000),
      (TargetPlatform.android, release.apkDownloadUrl, 25000000),
      (TargetPlatform.macOS, release.macosDownloadUrl, 22000000),
    ]) {
      debugDefaultTargetPlatformOverride = entry.$1;
      try {
        expect(release.platformDownloadUrl, entry.$2);
        expect(release.platformAssetSize, entry.$3);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });

  test('AppConfig has built-in cloud URLs and client config enabled by default', () async {
    await AppConfig.load();
    expect(AppConfig.isBackendEnabled, isTrue);
    expect(AppConfig.supabaseUrl, startsWith('https://'));
    expect(AppConfig.backendApiUrl, startsWith('https://'));
    expect(AppConfig.backendApiSecret, isNotEmpty);
    expect(AppConfig.googleWebClientId, isNotEmpty);
    expect(BackendService.cloudStatus.value, isA<CloudStatus>());
  });

  test('BackendService parses DD/MM/YYYY and 12-hour time accurately', () {
    final am = BackendService.parseScheduleDateTime('27/11/2026', '12:05 AM');
    final pm = BackendService.parseScheduleDateTime('27/11/2026', '02:30 PM');
    expect(am, DateTime(2026, 11, 27, 0, 5));
    expect(pm, DateTime(2026, 11, 27, 14, 30));
    expect(BackendService.parseScheduleDateTime('invalid', '10:00 AM'), isNull);
  });

  test('DateHelpers validates dates, weekdays, and future schedules', () {
    expect(DateHelpers.formatDmy(DateTime(2026, 11, 27)), '27/11/2026');
    expect(DateHelpers.weekdayName('27/11/2026'), 'Friday');
    expect(DateHelpers.parseDmy('31/02/2026'), isNull);
    expect(DateHelpers.isFutureDmyTime('27/11/2099', '09:15', true), isTrue);
    expect(DateHelpers.isFutureDmyTime('01/01/2020', '09:15', true), isFalse);
  });

  test('PdfParser extracts unique lowercase emails in background isolate', () async {
    final doc = PdfDocument();
    doc.pages.add().graphics.drawString(
      'Contact Alice@Example.com and bob@test.org or alice@example.com',
      PdfStandardFont(PdfFontFamily.helvetica, 12),
    );
    final bytes = await doc.save();
    doc.dispose();

    final emails = await PdfParser.extractEmailsFromPdfBytes(Uint8List.fromList(bytes));
    expect(emails, unorderedEquals(['alice@example.com', 'bob@test.org']));
  });

  test('SendNotificationMonitor tracks start, parallel count, and completion', () {
    final monitor = SendNotificationMonitor();
    ScheduledEmail makeCampaign(String id, String status, {int sent = 0, Map<String, String>? map}) =>
        ScheduledEmail(
          id: id,
          senderEmail: '$id@example.com',
          type: 'Multiple',
          recipients: ['a@example.com', 'b@example.com'],
          subject: 'Hello $id',
          body: '<p>Hi</p>',
          scheduledDate: '27/11/2026',
          scheduledTime: '06:00 PM',
          status: status,
          scheduleName: 'Camp $id',
          sentCount: sent,
          recipientStatuses: map,
        );

    // Initial launch seeds state without replaying old notifications.
    expect(monitor.evaluate([makeCampaign('1', 'Scheduled'), makeCampaign('2', 'Scheduled')]), isEmpty);

    // Campaign 1 starts.
    final start1 = monitor.evaluate([
      makeCampaign('1', 'Running', map: {'a@example.com': 'inProcess'}),
      makeCampaign('2', 'Scheduled'),
    ]);
    expect(start1.length, 1);
    expect(start1.first.kind, CampaignEventKind.started);
    expect(start1.first.activeParallelCount, 1);
    expect(SendNotificationMonitor.currentRecipient(start1.first.email), 'a@example.com');

    // Campaign 2 starts while Campaign 1 is still running -> parallel count is 2.
    final start2 = monitor.evaluate([
      makeCampaign('1', 'Doing it... (1/2)', sent: 1),
      makeCampaign('2', 'Running', map: {'b@example.com': 'inProcess'}),
    ]);
    expect(start2.length, 1);
    expect(start2.first.kind, CampaignEventKind.started);
    expect(start2.first.activeParallelCount, 2);

    // Campaign 1 finishes, Campaign 2 fails.
    final finish = monitor.evaluate([
      makeCampaign('1', 'Success', sent: 2),
      makeCampaign('2', 'Failed: 401'),
    ]);
    expect(finish.map((e) => e.kind), [CampaignEventKind.completed, CampaignEventKind.failed]);
    expect(finish.first.activeParallelCount, 0);
  });

  testWidgets('GlassContainer, ResponsiveCenter, and BlurredPageRoute render cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResponsiveCenter(
            maxWidth: 860,
            child: Builder(
              builder: (context) => GlassContainer(
                child: SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      BlurredPageRoute(builder: (_) => const Scaffold(body: Text('GlassPage'))),
                    ),
                    child: const Text('Open Glass'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final size = tester.getSize(find.byType(GlassContainer));
    expect(size.width, 860);
    await tester.tap(find.text('Open Glass'));
    await tester.pumpAndSettle();
    expect(find.text('GlassPage'), findsOneWidget);
  });

  testWidgets('UpdateDialog shows compact update popup immediately with preset result',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      expect(UpdateService.isNewerVersion('1.0.3', '1.0.2'), isTrue);
      expect(UpdateService.isNewerVersion('1.0.2', '1.0.2'), isFalse);

      final preset = UpdateCheckResult(
        hasUpdate: true,
        currentVersion: '1.0.2',
        latestRelease: ReleaseInfo(
          tagName: 'v1.0.3',
          version: '1.0.3',
          name: 'MailFlow v1.0.3',
          body: 'Faster sending + live blur updates',
          apkDownloadUrl: 'https://example.com/MailFlow-Android.apk',
          windowsDownloadUrl: 'https://example.com/MailFlow-Windows-Setup.exe',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UpdateDialog(initialResult: preset),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('New Version Available: v1.0.3'), findsOneWidget);
      expect(find.text('Download & Install'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('AppTheme light & dark themes and StorageService theme persistence work properly',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    expect(await StorageService.getThemeMode(), ThemeMode.system);

    await AppTheme.setThemeMode(ThemeMode.dark);
    expect(AppTheme.themeModeNotifier.value, ThemeMode.dark);
    expect(await StorageService.getThemeMode(), ThemeMode.dark);

    await AppTheme.setThemeMode(ThemeMode.light);
    expect(await StorageService.getThemeMode(), ThemeMode.light);

    final light = AppTheme.lightTheme;
    final dark = AppTheme.darkTheme;
    expect(light.primaryColor, AppTheme.primaryBlue);
    expect(light.scaffoldBackgroundColor, AppTheme.bgWhite);
    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF000000));
    expect(dark.popupMenuTheme.color, AppTheme.coffeeBean2);
  });

  test('DateHelpers.todayDmy returns DD/MM/YYYY for today', () {
    final now = DateTime.now();
    final expected =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    expect(DateHelpers.todayDmy(), expected);
  });

  test('StorageService saves and filters contacts across Single, Multiple, and PDF sources', () async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.saveContacts(['alice@example.com'], source: 'Single');
    await StorageService.saveContacts(['bob@example.com', 'alice@example.com'], source: 'Multiple');
    await StorageService.saveContacts(['carol@example.com'], source: 'PDF');

    final all = await StorageService.getContactsWithSources();
    expect(all.length, 3);
    final alice = all.firstWhere((c) => c.email == 'alice@example.com');
    expect(alice.sources, containsAll(['Single', 'Multiple']));
    expect(all.where((c) => c.sources.contains('PDF')).map((c) => c.email), ['carol@example.com']);

    await StorageService.deleteContact('bob@example.com');
    final afterDelete = await StorageService.getContactsWithSources();
    expect(afterDelete.length, 2);
  });

  test('StorageService saves and loads daily limits history per date', () async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.saveDailyLimitsSnapshot('28/11/2026', {'a@gmail.com': 12, 'b@gmail.com': 50});
    await StorageService.saveDailyLimitsSnapshot('27/11/2026', {'a@gmail.com': 5});

    final history = await StorageService.getDailyLimitsHistory();
    expect(history['28/11/2026']?['a@gmail.com'], 12);
    expect(history['28/11/2026']?['b@gmail.com'], 50);
    expect(history['27/11/2026']?['a@gmail.com'], 5);
  });

  test('UpdateService.downloadNotifier initializes cleanly in idle state', () {
    expect(UpdateService.downloadNotifier.value.status, UpdateDownloadStatus.idle);
    const snap = UpdateDownloadSnapshot(
      status: UpdateDownloadStatus.downloading,
      progress: 0.45,
      receivedBytes: 450,
      totalBytes: 1000,
      version: '1.1.2',
    );
    expect(snap.progress, 0.45);
    expect(snap.version, '1.1.2');
  });

  testWidgets('ThemeBlurOverlay has no active ImageFiltered blur on startup or after theme switch',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ThemeBlurOverlay(
          isDark: false,
          child: Scaffold(body: Text('Body')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ImageFiltered), findsNothing);

    // Toggle brightness -> mid-transition blur should be active briefly
    await tester.pumpWidget(
      const MaterialApp(
        home: ThemeBlurOverlay(
          isDark: true,
          child: Scaffold(body: Text('Body')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byType(ImageFiltered), findsOneWidget);

    // After transition completes, ImageFiltered must be gone
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ImageFiltered), findsNothing);
  });

  test('DateHelpers.isWeekendDmy detects Saturday and Sunday accurately', () {
    expect(DateHelpers.isWeekendDmy('28/11/2026'), isTrue); // Saturday
    expect(DateHelpers.isWeekendDmy('29/11/2026'), isTrue); // Sunday
    expect(DateHelpers.isWeekendDmy('30/11/2026'), isFalse); // Monday
  });

  test('StorageService saves, loads, updates, and deletes schedule drafts locally', () async {
    SharedPreferences.setMockInitialValues({});
    final draft = ScheduledEmail(
      id: 'draft_1',
      senderEmail: 'sender@gmail.com',
      type: 'Multiple',
      recipients: ['a@test.com', 'b@test.com'],
      subject: 'Draft Subject',
      body: '<p>Hello</p>',
      scheduledDate: '28/11/2026',
      scheduledTime: '03:00 PM',
      status: 'Draft',
      scheduleName: 'My Draft',
    );
    await StorageService.saveDraft(draft);
    var loaded = await StorageService.getDrafts();
    expect(loaded.length, 1);
    expect(loaded.first.scheduleName, 'My Draft');

    await StorageService.saveDraft(draft.copyWith(subject: 'Updated Draft'));
    loaded = await StorageService.getDrafts();
    expect(loaded.length, 1);
    expect(loaded.first.subject, 'Updated Draft');

    await StorageService.deleteDraft('draft_1');
    expect(await StorageService.getDrafts(), isEmpty);
  });

  test('DateHelpers.formatTime and formatShortDateTime format exact timestamps', () {
    final start = DateTime(2026, 11, 29, 14, 5, 9);
    final sameDay = DateTime(2026, 11, 29, 14, 7, 42);
    final nextDay = DateTime(2026, 11, 30, 9, 3, 5);

    expect(DateHelpers.formatTime(start), '02:05 PM');
    expect(DateHelpers.formatTime(start, withSeconds: true), '02:05:09 PM');
    expect(
      DateHelpers.formatShortDateTime(sameDay, referenceDate: start, withSeconds: true),
      '02:07:42 PM',
    );
    expect(
      DateHelpers.formatShortDateTime(nextDay, referenceDate: start, withSeconds: true),
      '30/11 09:03:05 AM',
    );
  });

  test('ScheduledEmail preserves recipientSendTimes, nextSendAt, and completedAt across toMap/fromMap', () {
    final t1 = DateTime(2026, 11, 29, 14, 0, 5);
    final t2 = DateTime(2026, 11, 29, 14, 2, 11);
    final email = ScheduledEmail(
      id: 'c1',
      senderEmail: 'sender@gmail.com',
      type: 'Multiple',
      recipients: ['a@test.com', 'b@test.com'],
      subject: 'Subj',
      body: 'Body',
      scheduledDate: '29/11/2026',
      scheduledTime: '02:00 PM',
      status: 'Success',
      recipientSendTimes: {'a@test.com': t1, 'b@test.com': t2},
      nextSendAt: t2,
      completedAt: t2,
    );

    final restored = ScheduledEmail.fromMap(email.toMap());
    expect(restored.recipientSendTimes['a@test.com'], t1);
    expect(restored.recipientSendTimes['b@test.com'], t2);
    expect(restored.nextSendAt, t2);
    expect(restored.completedAt, t2);
  });

  testWidgets('HtmlPreviewBox and CodePreviewToggle render HTML and switch modes',
      (WidgetTester tester) async {
    bool preview = false;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                CodePreviewToggle(
                  showPreview: preview,
                  onChanged: (v) => setState(() => preview = v),
                ),
                const HtmlPreviewBox(
                  htmlContent: '<p>Hello <b>World</b></p><a href="https://example.com">Visit</a>',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Code'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(preview, isTrue);
  });

  test('BackendService.computeSenderReservedByDate counts per-day reserved & sent slots accurately', () {
    final c1 = ScheduledEmail(
      id: 'c1',
      senderEmail: 'sender@gmail.com',
      type: 'Multiple',
      recipients: ['a@test.com', 'b@test.com'],
      subject: 'Today batch',
      body: '<p>Hi</p>',
      scheduledDate: '06/08/2026',
      scheduledTime: '10:00 AM',
      status: 'Scheduled',
      recipientStatuses: {'a@test.com': 'pending', 'b@test.com': 'sent'},
      recipientSendTimes: {
        'a@test.com': DateTime(2026, 8, 6, 10, 0),
        'b@test.com': DateTime(2026, 8, 6, 10, 2),
      },
    );
    final c2 = ScheduledEmail(
      id: 'c2',
      senderEmail: 'sender@gmail.com',
      type: 'Multiple',
      recipients: ['c@test.com'],
      subject: 'Failed ignored',
      body: '<p>Hi</p>',
      scheduledDate: '06/08/2026',
      scheduledTime: '11:00 AM',
      status: 'Running',
      recipientStatuses: {'c@test.com': 'failed'},
      recipientSendTimes: {'c@test.com': DateTime(2026, 8, 6, 11, 0)},
    );

    final reserved = BackendService.computeSenderReservedByDate([c1, c2], 'sender@gmail.com');
    expect(reserved['06/08/2026'], 2);
  });

  testWidgets('HtmlPreviewBox renders td[bgcolor] CTA button visibly', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HtmlPreviewBox(
            htmlContent:
                '<table><tr><td align="center" bgcolor="#1F3A5F" style="border-radius:4px;">'
                '<a href="https://drive.google.com/file/d/1yZ0OomPaBUrgKVy0s-cDvVyiBU65LDtS/view" '
                'style="color:#ffffff;">View My Resume</a></td></tr></table>',
          ),
        ),
      ),
    );
    expect(find.text('View My Resume'), findsOneWidget);
    final mat = tester.widget<Material>(
      find.ancestor(of: find.text('View My Resume'), matching: find.byType(Material)).first,
    );
    expect(mat.color, const Color(0xFF1F3A5F));
  });

  test('BackendService.buildMultiDayPlan splits PDF recipients across days respecting reserved counts', () {
    final email = ScheduledEmail(
      id: 'pdf_1',
      senderEmail: 'sender@gmail.com',
      type: 'PDF',
      recipients: List.generate(7, (i) => 'u$i@test.com'),
      subject: 'Subj',
      body: '<p>Hi</p>',
      scheduledDate: '05/08/2026',
      scheduledTime: '10:00 AM',
      dailyLimit: 3,
      delayMinutes: 2,
    );
    final plan = BackendService.buildMultiDayPlan(
      email,
      reservedByDate: {'06/08/2026': 50},
    );
    expect(plan.length, 3);
    expect(plan[0].dateDmy, '05/08/2026');
    expect(plan[0].items.length, 3);
    expect(plan[1].dateDmy, '07/08/2026');
    expect(plan[1].items.length, 3);
    // Skips Saturday 08/08/2026 and Sunday 09/08/2026 -> Monday 10/08/2026
    expect(plan[2].dateDmy, '10/08/2026');
    expect(plan[2].items.length, 1);
  });

  test('BackendService.buildMultiDayPlan takes remaining 20 on start day and 50/day on subsequent days for 400 recipients', () {
    final email = ScheduledEmail(
      id: 'pdf_400',
      senderEmail: 'sender@gmail.com',
      type: 'PDF',
      recipients: List.generate(400, (i) => 'r$i@example.com'),
      subject: 'Subj',
      body: '<p>Hi</p>',
      scheduledDate: '03/08/2026', // Monday
      scheduledTime: '09:00 AM',
      dailyLimit: 50,
      delayMinutes: 1,
    );
    final plan = BackendService.buildMultiDayPlan(
      email,
      reservedByDate: {'03/08/2026': 30},
    );
    expect(plan[0].dateDmy, '03/08/2026');
    expect(plan[0].items.length, 20);
    for (int i = 1; i <= 7; i++) {
      expect(plan[i].items.length, 50);
    }
    expect(plan[8].items.length, 30);
    final totalPlanned = plan.fold<int>(0, (sum, d) => sum + d.items.length);
    expect(totalPlanned, 400);
  });

  test('PdfParser extracts deduplicated emails from DOCX bytes and plain text', () async {
    final archive = Archive();
    final docXml = utf8.encode(
      '<w:document><w:body><w:p><w:r><w:t>Reach Alice@Test.com or bob@example.org</w:t></w:r></w:p></w:body></w:document>',
    );
    final headerXml = utf8.encode(
      '<w:hdr><w:p><w:r><w:t>CC: alice@test.com and carol@domain.io</w:t></w:r></w:p></w:hdr>',
    );
    archive.addFile(ArchiveFile('word/document.xml', docXml.length, docXml));
    archive.addFile(ArchiveFile('word/header1.xml', headerXml.length, headerXml));
    final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

    final extracted = await PdfParser.extractEmailsFromDocxBytes(zipBytes);
    expect(extracted, ['alice@test.com', 'bob@example.org', 'carol@domain.io']);

    final fromText = PdfParser.extractEmailsFromText('First: A@B.CO, second: a@b.co');
    expect(fromText, ['a@b.co']);
  });
}
