import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../models/scheduled_email.dart';
import '../theme/app_theme.dart';

enum CampaignEventKind { started, completed, failed }

class CampaignNotificationEvent {
  final CampaignEventKind kind;
  final ScheduledEmail email;
  final int activeParallelCount;
  final DateTime timestamp;

  CampaignNotificationEvent({
    required this.kind,
    required this.email,
    required this.activeParallelCount,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  String get displayName {
    if (email.scheduleName != null && email.scheduleName!.trim().isNotEmpty) {
      return email.scheduleName!.trim();
    }
    if (email.subject.trim().isNotEmpty) return email.subject.trim();
    return email.senderEmail;
  }
}

/// Evaluates campaign status transitions so Start, Parallel Progress, and Done
/// notifications fire accurately without replaying historical campaigns on launch.
class SendNotificationMonitor {
  bool _seeded = false;
  final Map<String, String> _lastStatusById = {};
  final Map<String, int> _lastSentById = {};
  String _lastProgressSignature = '';

  static bool isActiveStatus(String status) =>
      status == 'Running' ||
      status.startsWith('Doing') ||
      status.startsWith('Sending') ||
      status.startsWith('Day ') ||
      status.startsWith('Merge Day');

  static bool isDoneStatus(String status) => status == 'Success';

  static bool isFailedStatus(String status) => status.startsWith('Failed');

  static bool isWaitingNextDay(ScheduledEmail email) {
    if (email.status.contains('Done •')) return true;
    final nextAt = email.nextSendAt;
    if (nextAt == null) return false;
    final now = DateTime.now();
    if (DateTime(nextAt.year, nextAt.month, nextAt.day)
        .isAfter(DateTime(now.year, now.month, now.day))) {
      return true;
    }
    final maxExpectedGapSec = (email.delayMinutes * 60) + 180;
    return nextAt.difference(now).inSeconds > maxExpectedGapSec;
  }

  static String? currentRecipient(ScheduledEmail email) {
    for (final entry in email.recipientStatuses.entries) {
      if (entry.value == 'inProcess') return entry.key;
    }
    return null;
  }

  /// Computes transition events between snapshots and returns the newly emitted events.
  List<CampaignNotificationEvent> evaluate(List<ScheduledEmail> emails) {
    final active = emails.where((e) => isActiveStatus(e.status)).toList();
    final parallelCount = active.length;
    final events = <CampaignNotificationEvent>[];

    if (!_seeded) {
      for (final email in emails) {
        _lastStatusById[email.id] = email.status;
        _lastSentById[email.id] = email.sentCount;
      }
      _seeded = true;
      return events;
    }

    final currentIds = <String>{};
    for (final email in emails) {
      currentIds.add(email.id);
      final prevStatus = _lastStatusById[email.id];
      final wasActive = prevStatus != null && isActiveStatus(prevStatus);
      final nowActive = isActiveStatus(email.status);
      final wasDone = prevStatus != null && isDoneStatus(prevStatus);
      final nowDone = isDoneStatus(email.status);
      final wasFailed = prevStatus != null && isFailedStatus(prevStatus);
      final nowFailed = isFailedStatus(email.status);

      if (nowActive && !wasActive) {
        events.add(CampaignNotificationEvent(
          kind: CampaignEventKind.started,
          email: email,
          activeParallelCount: parallelCount,
        ));
      } else if (nowDone && !wasDone) {
        events.add(CampaignNotificationEvent(
          kind: CampaignEventKind.completed,
          email: email,
          activeParallelCount: parallelCount,
        ));
      } else if (nowFailed && !wasFailed) {
        events.add(CampaignNotificationEvent(
          kind: CampaignEventKind.failed,
          email: email,
          activeParallelCount: parallelCount,
        ));
      }

      _lastStatusById[email.id] = email.status;
      _lastSentById[email.id] = email.sentCount;
    }

    _lastStatusById.removeWhere((id, _) => !currentIds.contains(id));
    _lastSentById.removeWhere((id, _) => !currentIds.contains(id));
    return events;
  }

  bool shouldUpdateProgress(List<ScheduledEmail> active) {
    final sig = active.map((e) => '${e.id}:${e.sentCount}:${e.status}').join('|');
    if (sig == _lastProgressSignature) return false;
    _lastProgressSignature = sig;
    return true;
  }

  void reset() {
    _seeded = false;
    _lastStatusById.clear();
    _lastSentById.clear();
    _lastProgressSignature = '';
  }
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static final SendNotificationMonitor monitor = SendNotificationMonitor();
  static final StreamController<String> _tapController =
      StreamController<String>.broadcast();
  static Stream<String> get onNotificationTap => _tapController.stream;
  static String? _pendingInitialCampaignId;
  static bool _isInitialized = false;

  // Deduplication guard so background dispatcher + UI monitor don't double-ring the same alert.
  static final Map<String, String> _lastNotifiedEventById = {};

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get _isWindows => !kIsWeb && Platform.isWindows;
  static bool get _isApple => !kIsWeb && (Platform.isIOS || Platform.isMacOS);
  static bool get _isSupported => _isAndroid || _isWindows || _isApple;

  static int _preStartAlarmId(String campaignId) => 300000 + (campaignId.hashCode.abs() % 50000);
  static int _startAlarmId(String campaignId) => 400000 + (campaignId.hashCode.abs() % 50000);
  static const int _appNotifId = 1998;
  static const String _lastEventsMapPref = 'notif_last_events_map';
  static bool _clearedSummaryThisSession = false;

  static Future<bool> _canShowNotifications() async {
    if (!_isSupported) return false;
    if (_isAndroid) {
      try {
        final androidPlugin = _notificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        final enabled = await androidPlugin?.areNotificationsEnabled();
        if (enabled != null) return enabled;
      } catch (_) {}
      try {
        if (!(await Permission.notification.isGranted)) return false;
      } catch (_) {}
    }
    return true;
  }

  static Future<Map<String, String>> _loadPersistedEvents() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString(_lastEventsMapPref);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final e in decoded.entries) {
          _lastNotifiedEventById[e.key] = e.value.toString();
        }
      }
    } catch (_) {}
    return _lastNotifiedEventById;
  }

  static Future<void> _savePersistedEvent(String campaignId, String eventKey) async {
    _lastNotifiedEventById[campaignId] = eventKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastEventsMapPref, jsonEncode(_lastNotifiedEventById));
    } catch (_) {}
  }
  static const String updatePayload = 'app_update';
  static const String prefSoundKey = 'notif_sound_enabled';
  static const String prefVibrationKey = 'notif_vibration_enabled';
  static const String prefAlertsKey = 'notif_alerts_enabled';
  static const String prefSoundUriKey = 'notif_sound_uri';
  static const String prefSoundNameKey = 'notif_sound_name';

  static Future<({bool sound, bool vibration, bool alerts, String? soundUri})> _loadNotifPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (
        sound: prefs.getBool(prefSoundKey) ?? true,
        vibration: prefs.getBool(prefVibrationKey) ?? true,
        alerts: prefs.getBool(prefAlertsKey) ?? true,
        soundUri: prefs.getString(prefSoundUriKey),
      );
    } catch (_) {
      return (sound: true, vibration: true, alerts: true, soundUri: null);
    }
  }

  static String _channelId(
    String base,
    String? soundUri, {
    bool sound = true,
    bool vibration = true,
  }) {
    final flag = 's${sound ? 1 : 0}_v${vibration ? 1 : 0}';
    if (!sound || soundUri == null || soundUri.isEmpty) return '${base}_$flag';
    return '${base}_${flag}_${soundUri.hashCode.abs()}';
  }

  static Color get _notifAccentColor {
    final mode = AppTheme.themeModeNotifier.value;
    final isDark = mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            PlatformDispatcher.instance.platformBrightness == Brightness.dark);
    return isDark ? AppTheme.blackberryCream : AppTheme.primaryBlue;
  }

  static Future<void> initialize() async {
    if (_isInitialized || !_isSupported) return;
    tz_data.initializeTimeZones();

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestSoundPermission: true,
      requestBadgePermission: true,
    );
    const windowsSettings = WindowsInitializationSettings(
      appName: 'MailFlow',
      appUserModelId: 'com.mailflow.app',
      guid: 'a7f3c8b2-4f19-4d2e-9b1c-8e2d7f6a1094',
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      windows: windowsSettings,
    );

    await _notificationsPlugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload?.trim();
        if (payload != null && payload.isNotEmpty) {
          _tapController.add(payload);
        }
      },
    );
    try {
      final launchDetails = await _notificationsPlugin.getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload?.trim();
      if ((launchDetails?.didNotificationLaunchApp ?? false) &&
          launchPayload != null &&
          launchPayload.isNotEmpty) {
        _pendingInitialCampaignId = launchPayload;
      }
    } catch (_) {}
    if (_isAndroid) {
      await _notificationsPlugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }
    _isInitialized = true;
  }

  /// Returns and clears the campaign ID if the app was cold-launched by tapping a notification.
  static String? consumeInitialCampaignId() {
    final id = _pendingInitialCampaignId;
    _pendingInitialCampaignId = null;
    return id;
  }

  static String _labelFor(ScheduledEmail email) {
    if (email.scheduleName != null && email.scheduleName!.trim().isNotEmpty) {
      return email.scheduleName!.trim();
    }
    if (email.subject.trim().isNotEmpty) return email.subject.trim();
    return email.senderEmail;
  }

  /// Processes a full list of campaigns, firing Start / Done system sounds and
  /// silent live progress notifications (with parallel count when > 1 are active).
  static Future<List<CampaignNotificationEvent>> handleSnapshot(
    List<ScheduledEmail> emails,
  ) async {
    final events = monitor.evaluate(emails);
    final active = emails
        .where((e) =>
            SendNotificationMonitor.isActiveStatus(e.status) &&
            !SendNotificationMonitor.isWaitingNextDay(e))
        .toList();

    if (!await _canShowNotifications()) {
      await cancelNotification(_appNotifId);
      return events;
    }

    await _loadPersistedEvents();
    final newlyDoneLines = <String>[];
    ScheduledEmail? primaryEventEmail;
    bool primaryFailed = false;
    bool hasStartedEvent = false;

    for (final ev in events) {
      if (ev.kind == CampaignEventKind.started) {
        if (!SendNotificationMonitor.isWaitingNextDay(ev.email) &&
            _lastNotifiedEventById[ev.email.id] != 'started') {
          await _savePersistedEvent(ev.email.id, 'started');
          await cancelExactCampaignAlarms(ev.email.id);
          hasStartedEvent = true;
          primaryEventEmail ??= ev.email;
        }
      } else if (ev.kind == CampaignEventKind.completed || ev.kind == CampaignEventKind.failed) {
        final failed = ev.kind == CampaignEventKind.failed;
        final key = failed ? 'failed:${ev.email.status}' : 'completed';
        if (_lastNotifiedEventById[ev.email.id] != key) {
          await _savePersistedEvent(ev.email.id, key);
          await cancelExactCampaignAlarms(ev.email.id);
          newlyDoneLines.add('✓ ${_labelFor(ev.email)}: ${failed ? 'Failed' : 'Completed (${ev.email.sentCount}/${ev.email.recipients.length})'}');
          primaryEventEmail = ev.email;
          primaryFailed = failed;
        }
      }
    }

    for (final e in emails) {
      if (SendNotificationMonitor.isWaitingNextDay(e) && e.sentCount > 0) {
        final dayKey = 'day_done:${e.id}:${e.sentCount}';
        if (_lastNotifiedEventById[e.id] != dayKey) {
          await _savePersistedEvent(e.id, dayKey);
          newlyDoneLines.add('✓ ${_labelFor(e)}: Day Batch Done (${e.sentCount}/${e.recipients.length})');
          primaryEventEmail ??= e;
        }
      }
    }

    if (newlyDoneLines.isNotEmpty) {
      _clearedSummaryThisSession = false;
      await _showSingleConsolidatedNotification(
        active: active,
        completedLines: newlyDoneLines,
        primaryEmail: primaryEventEmail!,
        isTerminalOrBatchDone: true,
        failed: primaryFailed,
      );
    } else if (hasStartedEvent && active.isNotEmpty) {
      _clearedSummaryThisSession = false;
      await _showSingleConsolidatedNotification(
        active: active,
        completedLines: const [],
        primaryEmail: primaryEventEmail ?? active.first,
        isTerminalOrBatchDone: false,
      );
    } else if (active.isEmpty && !_clearedSummaryThisSession) {
      _clearedSummaryThisSession = true;
      await cancelNotification(_appNotifId);
    }

    return events;
  }

  static Future<void> _showSingleConsolidatedNotification({
    required List<ScheduledEmail> active,
    required List<String> completedLines,
    required ScheduledEmail primaryEmail,
    required bool isTerminalOrBatchDone,
    bool failed = false,
  }) async {
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await initialize();

    final lines = <String>[
      ...completedLines,
      for (final e in active)
        '▸ ${_labelFor(e)}: ${e.sentCount}/${e.recipients.length} sending',
    ];

    final String title;
    final String body;
    if (completedLines.isNotEmpty && active.isNotEmpty) {
      title = 'MailFlow: ${active.length} Running • ${completedLines.length} Done';
      body = lines.join(' | ');
    } else if (completedLines.isNotEmpty) {
      final name = _labelFor(primaryEmail);
      title = failed
          ? 'Failed: $name'
          : (SendNotificationMonitor.isWaitingNextDay(primaryEmail)
              ? 'Day Batch Completed: $name'
              : 'Done: $name');
      body = completedLines.first.replaceFirst('✓ ', '');
    } else {
      final name = _labelFor(primaryEmail);
      title = active.length == 1
          ? 'Sending Started: $name'
          : '${active.length} Schedules Sending';
      body = lines.join(' | ');
    }

    final channelBase = isTerminalOrBatchDone ? 'mailflow_sending_done_v2' : 'mailflow_sending_start_v2';
    final channelName = isTerminalOrBatchDone ? 'Mail Sending Completed' : 'Mail Sending Started';

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId(
          channelBase,
          prefs.soundUri,
          sound: prefs.sound,
          vibration: prefs.vibration,
        ),
        channelName,
        channelDescription: 'Single consolidated MailFlow campaign notification',
        importance: Importance.high,
        priority: Priority.high,
        playSound: prefs.sound,
        sound: (prefs.sound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: prefs.vibration,
        vibrationPattern: prefs.vibration ? Int64List.fromList([0, 220, 110, 220]) : null,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
        styleInformation: lines.length > 1
            ? InboxStyleInformation(lines, contentTitle: title, summaryText: 'MailFlow')
            : null,
        color: _notifAccentColor,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      macOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      windows: WindowsNotificationDetails(
        audio: prefs.sound
            ? WindowsNotificationAudio.preset(
                sound: isTerminalOrBatchDone
                    ? WindowsNotificationSound.defaultSound
                    : WindowsNotificationSound.mail,
              )
            : WindowsNotificationAudio.silent(),
        subtitle: primaryEmail.senderEmail,
      ),
    );

    await _notificationsPlugin.show(
      id: _appNotifId,
      title: title,
      body: body,
      notificationDetails: details,
      payload: primaryEmail.id,
    );
  }

  /// Fires 60s before a scheduled campaign starts and updates silently each second
  /// using the single per-schedule notification ID.
  static Future<void> showPreStartCountdownNotification(
    ScheduledEmail email,
    int secondsLeft, {
    bool silent = false,
  }) async {
    if (!_isSupported) return;
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await initialize();
    final name = _labelFor(email);
    final total = email.recipients.length;
    final pct = ((60 - secondsLeft) / 60 * 100).round().clamp(0, 100);
    final useSound = !silent && prefs.sound;
    final useVibe = !silent && prefs.vibration;

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        silent
            ? 'mailflow_sending_progress'
            : _channelId('mailflow_sending_start', prefs.soundUri, sound: useSound, vibration: useVibe),
        silent ? 'Live Sending Progress' : 'Mail Sending Started',
        channelDescription: 'Countdown and live progress for scheduled emails',
        importance: silent ? Importance.low : Importance.high,
        priority: silent ? Priority.low : Priority.high,
        playSound: useSound,
        sound: (useSound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: useVibe,
        vibrationPattern: useVibe ? Int64List.fromList([0, 180, 90, 180]) : null,
        onlyAlertOnce: true,
        ongoing: false,
        autoCancel: true,
        showProgress: true,
        maxProgress: 60,
        progress: (60 - secondsLeft).clamp(0, 60),
        color: _notifAccentColor,
      ),
      iOS: DarwinNotificationDetails(presentAlert: !silent, presentBanner: !silent, presentSound: useSound),
      macOS: DarwinNotificationDetails(presentAlert: !silent, presentBanner: !silent, presentSound: useSound),
      windows: WindowsNotificationDetails(
        audio: !useSound ? WindowsNotificationAudio.silent() : WindowsNotificationAudio.preset(sound: WindowsNotificationSound.mail),
        subtitle: email.senderEmail,
        progressBars: [
          WindowsProgressBar(
            id: 'pre_${email.id}',
            title: '$name • Starting in ${secondsLeft}s',
            status: '$total recipient${total == 1 ? '' : 's'}',
            value: (pct / 100).clamp(0.0, 1.0),
          ),
        ],
      ),
    );

    await _notificationsPlugin.show(
      id: _appNotifId,
      title: 'Starting Soon: $name (${secondsLeft}s)',
      body: 'Starts in ${secondsLeft}s • $total recipient${total == 1 ? '' : 's'}',
      notificationDetails: details,
      payload: email.id,
    );
  }

  static Future<void> _zonedScheduleWithFallback({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails details,
    required String payload,
  }) async {
    try {
      await _notificationsPlugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: payload,
      );
    } catch (_) {
      try {
        await _notificationsPlugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        );
      } catch (_) {}
    }
  }

  /// Schedules exact OS-level AlarmManager notifications (60s before start & at start)
  /// so alerts fire on time even when the app is completely closed or in Doze mode.
  static Future<void> scheduleExactCampaignAlarms(
    ScheduledEmail email,
    DateTime startDt,
  ) async {
    if (!_isAndroid || email.status != 'Scheduled') return;
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await initialize();
    final now = DateTime.now();
    final name = _labelFor(email);
    final total = email.recipients.length;
    final preStartAt = startDt.subtract(const Duration(seconds: 60));

    final startDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId('mailflow_sending_start', prefs.soundUri, sound: prefs.sound, vibration: prefs.vibration),
        'Mail Sending Started',
        channelDescription: 'Plays system sound when automated email sending begins',
        importance: Importance.max,
        priority: Priority.high,
        playSound: prefs.sound,
        sound: (prefs.sound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: prefs.vibration,
        ongoing: false,
        autoCancel: true,
        color: _notifAccentColor,
      ),
    );

    if (preStartAt.isAfter(now.add(const Duration(seconds: 5)))) {
      await _zonedScheduleWithFallback(
        id: _preStartAlarmId(email.id),
        title: 'Starting Soon: $name (60s)',
        body: 'Starts in 60s • $total recipient${total == 1 ? '' : 's'}',
        scheduledDate: tz.TZDateTime.from(preStartAt.toUtc(), tz.UTC),
        details: startDetails,
        payload: email.id,
      );
    }

    if (startDt.isAfter(now.add(const Duration(seconds: 5)))) {
      await _zonedScheduleWithFallback(
        id: _startAlarmId(email.id),
        title: 'Sending Started: $name',
        body: 'Sending to $total recipient${total == 1 ? '' : 's'} • ${email.senderEmail}',
        scheduledDate: tz.TZDateTime.from(startDt.toUtc(), tz.UTC),
        details: startDetails,
        payload: email.id,
      );
    }
  }

  /// Cancels exact scheduled alarms for a campaign when paused, deleted, or completed.
  static Future<void> cancelExactCampaignAlarms(String campaignId) async {
    if (!_isAndroid) return;
    try {
      await _notificationsPlugin.cancel(id: _preStartAlarmId(campaignId));
      await _notificationsPlugin.cancel(id: _startAlarmId(campaignId));
    } catch (_) {}
  }

  /// Fires immediately when a campaign starts sending, with system notification sound.
  static Future<void> showSendingStartedNotification(
    ScheduledEmail email, {
    int parallelCount = 1,
  }) async {
    if (!_isSupported) return;
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await _loadPersistedEvents();
    if (_lastNotifiedEventById[email.id] == 'started') return;
    await _savePersistedEvent(email.id, 'started');

    await initialize();
    final name = _labelFor(email);
    final total = email.recipients.length;
    final parallelNote = parallelCount > 1 ? ' • $parallelCount running in parallel' : '';

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId('mailflow_sending_start_v2', prefs.soundUri, sound: prefs.sound, vibration: prefs.vibration),
        'Mail Sending Started',
        channelDescription: 'Plays system sound when automated email sending begins',
        importance: Importance.max,
        priority: Priority.high,
        playSound: prefs.sound,
        sound: (prefs.sound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: prefs.vibration,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
        color: _notifAccentColor,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      macOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      windows: WindowsNotificationDetails(
        audio: prefs.sound ? WindowsNotificationAudio.preset(sound: WindowsNotificationSound.mail) : WindowsNotificationAudio.silent(),
        subtitle: email.senderEmail,
      ),
    );

    await cancelExactCampaignAlarms(email.id);
    await _notificationsPlugin.show(
      id: _appNotifId,
      title: 'Sending Started: $name',
      body: 'Dispatching $total recipient${total == 1 ? '' : 's'}$parallelNote',
      notificationDetails: details,
      payload: email.id,
    );
  }

  /// Updates a single consolidated notification showing all active schedules.
  static Future<void> showConsolidatedActiveNotification(
    List<ScheduledEmail> active,
  ) async {
    if (!_isSupported) return;
    final live = active.where((e) => !SendNotificationMonitor.isWaitingNextDay(e)).toList();
    if (live.isEmpty || !await _canShowNotifications()) {
      await cancelNotification(_appNotifId);
      return;
    }
    await initialize();

    final totalSent = live.fold<int>(0, (s, e) => s + e.sentCount);
    final totalAll = live.fold<int>(0, (s, e) => s + e.recipients.length);
    final now = DateTime.now();
    final lines = live.map((e) {
      final nextSec = e.nextSendAt?.difference(now).inSeconds;
      final maxGap = (e.delayMinutes * 60) + 120;
      final nextLabel = (nextSec != null && nextSec > 0 && nextSec <= maxGap) ? ' • Next ${nextSec}s' : '';
      return '${_labelFor(e)}: ${e.sentCount}/${e.recipients.length} sent$nextLabel';
    }).toList();
    final title = live.length == 1
        ? 'Sending: ${_labelFor(live.first)}'
        : '${live.length} Schedules Sending in Parallel';
    final summary = '$totalSent / $totalAll emails sent';

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'mailflow_sending_progress',
        'Live Sending Progress',
        channelDescription: 'Silent live progress for active email dispatches',
        importance: Importance.low,
        priority: Priority.low,
        playSound: false,
        onlyAlertOnce: true,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
        styleInformation: InboxStyleInformation(
          lines,
          contentTitle: title,
          summaryText: summary,
        ),
        color: _notifAccentColor,
      ),
      iOS: const DarwinNotificationDetails(presentAlert: false, presentSound: false),
      macOS: const DarwinNotificationDetails(presentAlert: false, presentSound: false),
      windows: WindowsNotificationDetails(
        audio: WindowsNotificationAudio.silent(),
        subtitle: '${live.length} active schedule${live.length == 1 ? '' : 's'}',
      ),
    );

    await _notificationsPlugin.show(
      id: _appNotifId,
      title: title,
      body: lines.join(' | '),
      notificationDetails: details,
      payload: live.first.id,
    );
  }

  /// Fires when a campaign finishes (Success or Failed), clearing its ongoing
  /// progress bar and playing the system notification sound.
  static Future<void> showSendingDoneNotification(
    ScheduledEmail email, {
    bool failed = false,
    int parallelRemaining = 0,
  }) async {
    if (!_isSupported) return;
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await _loadPersistedEvents();
    final key = failed ? 'failed:${email.status}' : 'completed';
    if (_lastNotifiedEventById[email.id] == key) return;
    await _savePersistedEvent(email.id, key);

    await initialize();

    final name = _labelFor(email);
    final total = email.recipients.length;
    final sent = email.sentCount;
    final stillRunning =
        parallelRemaining > 0 ? ' • $parallelRemaining still running' : '';

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId('mailflow_sending_done_v2', prefs.soundUri, sound: prefs.sound, vibration: prefs.vibration),
        'Mail Sending Completed',
        channelDescription: 'Plays system sound when an email campaign finishes',
        importance: Importance.max,
        priority: Priority.high,
        playSound: prefs.sound,
        sound: (prefs.sound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: prefs.vibration,
        vibrationPattern: prefs.vibration ? Int64List.fromList([0, 220, 110, 220]) : null,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
        color: _notifAccentColor,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      macOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      windows: WindowsNotificationDetails(
        audio: prefs.sound ? WindowsNotificationAudio.preset(sound: WindowsNotificationSound.defaultSound) : WindowsNotificationAudio.silent(),
        subtitle: email.senderEmail,
      ),
    );

    await cancelExactCampaignAlarms(email.id);
    await _notificationsPlugin.show(
      id: _appNotifId,
      title: failed ? 'Failed: $name' : 'Done: $name',
      body: failed
          ? '${email.status}$stillRunning'
          : 'All $sent/$total emails sent successfully$stillRunning',
      notificationDetails: details,
      payload: email.id,
    );
  }

  static Future<void> cancelNotification(int id) async {
    if (!_isSupported || !_isInitialized) return;
    await _notificationsPlugin.cancel(id: id);
  }

  static Future<void> showDayBatchCompletedNotification(ScheduledEmail email) async {
    if (!_isSupported) return;
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await initialize();
    await cancelNotification(_appNotifId);
    final name = _labelFor(email);
    final nextStr = email.nextSendAt != null
        ? 'Next batch: ${email.nextSendAt!.day.toString().padLeft(2, '0')}/${email.nextSendAt!.month.toString().padLeft(2, '0')} '
          '${(email.nextSendAt!.hour % 12 == 0 ? 12 : email.nextSendAt!.hour % 12).toString().padLeft(2, '0')}:'
          '${email.nextSendAt!.minute.toString().padLeft(2, '0')} ${email.nextSendAt!.hour < 12 ? 'AM' : 'PM'}'
        : 'Shifted to next working day';
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId('mailflow_sending_done_v2', prefs.soundUri, sound: prefs.sound, vibration: prefs.vibration),
        'Mail Sending Completed',
        channelDescription: 'Plays system sound when an email campaign or daily batch finishes',
        importance: Importance.high,
        priority: Priority.high,
        playSound: prefs.sound,
        sound: (prefs.sound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: prefs.vibration,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
        color: _notifAccentColor,
      ),
      iOS: const DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: true),
      macOS: const DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: true),
    );
    await _notificationsPlugin.show(
      id: _appNotifId,
      title: 'Day Batch Completed: $name',
      body: '${email.sentCount}/${email.recipients.length} sent • $nextStr',
      notificationDetails: details,
      payload: email.id,
    );
  }

  /// Clears deduplication state when a user explicitly resets/resends a campaign.
  static void clearCampaignAlertState(String campaignId) {
    _lastNotifiedEventById.remove(campaignId);
  }

  /// Sends a local notification with system default sound & vibration for app updates.
  static Future<void> showUpdateNotification({
    required String newVersion,
    String? body,
  }) async {
    if (!await _canShowNotifications()) return;
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await initialize();

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId('mailflow_updates_v2', prefs.soundUri, sound: prefs.sound, vibration: prefs.vibration),
        'Software Updates',
        channelDescription: 'Notifications for new MailFlow versions and updates',
        importance: Importance.max,
        priority: Priority.high,
        playSound: prefs.sound,
        sound: (prefs.sound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: prefs.vibration,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
        color: _notifAccentColor,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      macOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      windows: WindowsNotificationDetails(
        audio: prefs.sound ? WindowsNotificationAudio.preset(sound: WindowsNotificationSound.defaultSound) : WindowsNotificationAudio.silent(),
      ),
    );

    await _notificationsPlugin.show(
      id: _appNotifId,
      title: 'MailFlow Update Available (v$newVersion)',
      body: body ?? 'A new update is ready! Tap to download and install.',
      notificationDetails: details,
      payload: updatePayload,
    );
  }

  /// Shows or updates a swipe-removable progress notification while an update downloads.
  static Future<void> showUpdateDownloadProgress({
    required String version,
    required int progressPct,
    required String subtitle,
    bool indeterminate = false,
  }) async {
    if (!await _canShowNotifications()) return;
    await initialize();

    final pct = progressPct.clamp(0, 100);
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'mailflow_update_download_v2',
        'Update Downloads',
        channelDescription: 'Real-time progress while downloading MailFlow updates',
        importance: Importance.low,
        priority: Priority.low,
        playSound: false,
        onlyAlertOnce: true,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
      ),
      iOS: const DarwinNotificationDetails(presentAlert: false, presentSound: false),
      macOS: const DarwinNotificationDetails(presentAlert: false, presentSound: false),
      windows: WindowsNotificationDetails(
        audio: WindowsNotificationAudio.silent(),
        progressBars: [
          WindowsProgressBar(
            id: 'update_dl',
            title: 'Downloading MailFlow v$version',
            status: subtitle,
            value: indeterminate ? null : pct / 100.0,
          ),
        ],
      ),
    );

    await _notificationsPlugin.show(
      id: _appNotifId,
      title: 'Downloading MailFlow v$version ($pct%)',
      body: subtitle,
      notificationDetails: details,
      payload: updatePayload,
    );
  }

  /// Replaces the progress notification with a ready-to-install alert.
  static Future<void> showUpdateDownloadComplete(String version) async {
    if (!await _canShowNotifications()) return;
    final prefs = await _loadNotifPrefs();
    if (!prefs.alerts) return;
    await initialize();

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId('mailflow_updates_v2', prefs.soundUri, sound: prefs.sound, vibration: prefs.vibration),
        'Software Updates',
        channelDescription: 'Notifications for new MailFlow versions and updates',
        importance: Importance.max,
        priority: Priority.high,
        playSound: prefs.sound,
        sound: (prefs.sound && prefs.soundUri != null && prefs.soundUri!.isNotEmpty)
            ? UriAndroidNotificationSound(prefs.soundUri!)
            : null,
        enableVibration: prefs.vibration,
        vibrationPattern: prefs.vibration ? Int64List.fromList([0, 220, 110, 220]) : null,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
      macOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentSound: prefs.sound),
    );

    await _notificationsPlugin.show(
      id: _appNotifId,
      title: 'MailFlow v$version Downloaded',
      body: 'Tap to complete installation.',
      notificationDetails: details,
      payload: updatePayload,
    );
  }

  /// Replaces the progress notification with an error alert if download fails.
  static Future<void> showUpdateDownloadFailed(String message) async {
    if (!await _canShowNotifications()) return;
    await initialize();

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'mailflow_updates_v2',
        'Software Updates',
        channelDescription: 'Notifications for new MailFlow versions and updates',
        importance: Importance.high,
        priority: Priority.high,
        ongoing: false,
        autoCancel: true,
        showProgress: false,
      ),
    );

    await _notificationsPlugin.show(
      id: _appNotifId,
      title: 'Update Download Failed',
      body: message,
      notificationDetails: details,
      payload: updatePayload,
    );
  }
}
