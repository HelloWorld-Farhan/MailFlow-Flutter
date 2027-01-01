import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/scheduled_email.dart';
import '../utils/date_helpers.dart';
import 'app_config.dart';
import 'background_sync_service.dart';
import 'storage_service.dart';

enum CloudStatus { connecting, connected, slow, offline }

class MultiDayPlanItem {
  final String email;
  final DateTime? sendAt;
  final String status;

  const MultiDayPlanItem({
    required this.email,
    this.sendAt,
    this.status = 'pending',
  });
}

class MultiDayPlanDay {
  final int dayNumber;
  final String dateDmy;
  final List<MultiDayPlanItem> items;

  const MultiDayPlanDay({
    required this.dayNumber,
    required this.dateDmy,
    required this.items,
  });

  int get sentCount => items.where((i) => i.status == 'sent').length;
}

/// Client for MailFlow Cloudflare Worker API, Supabase REST, and Supabase Realtime.
class BackendService {
  static final http.Client _client = http.Client();
  static final ValueNotifier<CloudStatus> cloudStatus =
      ValueNotifier<CloudStatus>(CloudStatus.connecting);
  static String? lastCloudError;
  static int lastLatencyMs = 0;
  static Timer? _healthPollTimer;
  static final StreamController<void> _changesController =
      StreamController<void>.broadcast();
  static Stream<void> get onDataChanged => _changesController.stream;

  static const String _cacheCampaignsKey = 'mailflow_cache_campaigns_v1';
  static const String _cacheLimitsKey = 'mailflow_cache_limits_v1';
  static List<ScheduledEmail>? cachedCampaigns;
  static Map<String, int>? cachedDailyLimits;

  /// Loads last known campaigns and daily limits from disk into memory for instant frame-0 UI.
  static Future<void> warmCacheFromDisk() async {
    if (cachedCampaigns != null && cachedDailyLimits != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (cachedCampaigns == null) {
        final raw = prefs.getString(_cacheCampaignsKey);
        if (raw != null && raw.isNotEmpty) {
          final list = jsonDecode(raw) as List<dynamic>;
          cachedCampaigns = list
              .map((e) => ScheduledEmail.fromMap(Map<String, dynamic>.from(e as Map)))
              .toList();
        }
      }
      if (cachedDailyLimits == null) {
        final raw = prefs.getString(_cacheLimitsKey);
        if (raw != null && raw.isNotEmpty) {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          cachedDailyLimits = {
            for (final entry in map.entries) entry.key: (entry.value as num).toInt(),
          };
        }
      }
    } catch (_) {}
  }

  static WebSocket? _socket;
  static Timer? _heartbeatTimer;
  static Timer? _reconnectTimer;
  static Timer? _realtimeDebounce;
  static bool _realtimeWanted = false;
  static int _refCounter = 1;

  static Map<String, String> get _workerHeaders => {
        'Authorization': 'Bearer ${AppConfig.backendApiSecret}',
        'Content-Type': 'application/json',
        'User-Agent': 'MailFlow-App/1.0',
      };

  static Map<String, String> get _supabaseHeaders => {
        'apikey': AppConfig.supabaseAnonKey,
        'Authorization': 'Bearer ${AppConfig.supabaseAnonKey}',
        'Content-Type': 'application/json',
      };

  /// Parses `DD/MM/YYYY` + `HH:MM AM/PM` into a local DateTime.
  static DateTime? parseScheduleDateTime(String dateStr, String timeStr) {
    final tParts = timeStr.trim().split(' ');
    if (DateHelpers.parseDmy(dateStr) == null || tParts.length != 2) return null;
    try {
      return DateHelpers.parseScheduleDateTime(dateStr, timeStr);
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> _sendWorkerRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 15),
    Set<int> okStatuses = const {200},
    String errorLabel = 'Request failed',
  }) async {
    final uri = Uri.parse('${AppConfig.backendApiUrl}$path');
    final encoded = body != null ? jsonEncode(body) : null;
    final Future<http.Response> req;
    if (method == 'GET') {
      req = _client.get(uri, headers: _workerHeaders);
    } else if (method == 'DELETE') {
      req = _client.delete(uri, headers: _workerHeaders);
    } else if (method == 'PATCH') {
      req = _client.patch(uri, headers: _workerHeaders, body: encoded);
    } else {
      req = _client.post(uri, headers: _workerHeaders, body: encoded);
    }
    final res = await req.timeout(timeout);
    if (!okStatuses.contains(res.statusCode)) {
      throw Exception('$errorLabel (${res.statusCode}): ${res.body}');
    }
    if (res.body.isEmpty) return {};
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// Verifies the deployed Worker `/health` endpoint and updates [cloudStatus].
  static Future<Map<String, dynamic>> checkHealth() async {
    try {
      final data = await _sendWorkerRequest(
        'GET',
        '/health',
        timeout: const Duration(seconds: 5),
        errorLabel: 'Health check failed',
      );
      lastCloudError = null;
      cloudStatus.value = CloudStatus.connected;
      return data;
    } catch (e) {
      final raw = e.toString().toLowerCase();
      final isOffline = e is SocketException ||
          e is TimeoutException ||
          e is http.ClientException ||
          raw.contains('socketexception') ||
          raw.contains('failed host lookup') ||
          raw.contains('network is unreachable') ||
          raw.contains('timed out');
      lastCloudError = isOffline
          ? 'No internet connection'
          : 'Cloud service temporarily unavailable';
      cloudStatus.value = CloudStatus.offline;
      rethrow;
    }
  }

  /// Checks Worker health, measures round-trip latency (`slow` vs `connected` vs `offline`),
  /// ensures Realtime socket is connected, and triggers overdue dispatch when coming back online.
  static Future<bool> verifyCloudConnection() async {
    final wasOffline = cloudStatus.value == CloudStatus.offline;
    final sw = Stopwatch()..start();
    try {
      await checkHealth();
      sw.stop();
      lastLatencyMs = sw.elapsedMilliseconds;
      lastCloudError = null;
      cloudStatus.value = lastLatencyMs > 1800 ? CloudStatus.slow : CloudStatus.connected;
      if (_socket == null) {
        await _connectSocket();
      }
      if (wasOffline) {
        // Reconnected after internet outage — immediately flush any overdue scheduled jobs.
        unawaited(triggerTick().catchError((_) => <String, dynamic>{}));
      }
      return true;
    } catch (e) {
      sw.stop();
      lastCloudError = e.toString();
      cloudStatus.value = CloudStatus.offline;
      return false;
    }
  }

  /// Sends Google `serverAuthCode` to Worker `/oauth/exchange` to store an encrypted refresh token.
  static Future<String> exchangeServerAuthCode(String serverAuthCode) async {
    final data = await _sendWorkerRequest(
      'POST',
      '/oauth/exchange',
      body: {'serverAuthCode': serverAuthCode},
      timeout: const Duration(seconds: 20),
      errorLabel: 'OAuth exchange failed',
    );
    return (data['senderEmail'] ?? '').toString();
  }

  /// Schedules a campaign on the backend Worker (computes multi-day `send_at` slots).
  static Future<String> createCampaign(ScheduledEmail email) async {
    final startLocal = parseScheduleDateTime(email.scheduledDate, email.scheduledTime);
    if (startLocal == null) {
      throw Exception('Invalid schedule date/time format.');
    }

    final deviceId = await StorageService.getDeviceId();
    final payload = {
      'deviceId': deviceId,
      'scheduleName': email.scheduleName,
      'senderEmail': email.senderEmail,
      'type': email.isMerged ? 'Merged' : email.type,
      'subject': email.subject,
      'body': email.body,
      'recipients': email.recipients,
      'startAtIso': startLocal.toUtc().toIso8601String(),
      'dailyLimit': email.dailyLimit > 0 ? email.dailyLimit : (email.type == 'PDF' ? 40 : 50),
      'delayMinutes': email.delayMinutes,
      'forceWeekend': email.forceWeekend,
      'queuedAfter': email.queuedAfter,
      'timezoneOffsetMinutes': startLocal.timeZoneOffset.inMinutes,
      'pdfName': email.pdfName,
      'scheduledDate': email.scheduledDate,
      'scheduledTime': email.scheduledTime,
      if (email.isMerged ||
          (email.subjectTemplateName != null && email.subjectTemplateName!.isNotEmpty) ||
          (email.bodyTemplateName != null && email.bodyTemplateName!.isNotEmpty) ||
          (email.resentAt != null && email.resentAt!.isNotEmpty))
        'mergeMeta': {
          if (email.isMerged) ...{
            'mergedSourceIds': email.mergedSourceIds,
            'mergeContributions': email.mergeContributions,
            'mergeSourceNames': email.mergeSourceNames,
          },
          if (email.subjectTemplateName != null && email.subjectTemplateName!.isNotEmpty)
            'subjectTemplateName': email.subjectTemplateName,
          if (email.bodyTemplateName != null && email.bodyTemplateName!.isNotEmpty)
            'bodyTemplateName': email.bodyTemplateName,
          if (email.resentAt != null && email.resentAt!.isNotEmpty)
            'resentAt': email.resentAt,
        },
    };

    final data = await _sendWorkerRequest(
      'POST',
      '/campaigns',
      body: payload,
      timeout: const Duration(seconds: 30),
      okStatuses: const {200, 201},
      errorLabel: 'Schedule failed',
    );
    unawaited(BackgroundSyncService.scheduleCampaignWake(email));
    _changesController.add(null);
    return (data['campaignId'] ?? '').toString();
  }

  static Future<void> pauseCampaign(String id) async {
    await _sendWorkerRequest('POST', '/campaigns/$id/pause', errorLabel: 'Pause failed');
    _changesController.add(null);
  }

  /// Dynamically updates subject/body on an active, paused, or scheduled campaign.
  static Future<void> updateCampaignContent({
    required String id,
    String? subject,
    String? body,
  }) async {
    await _sendWorkerRequest(
      'PATCH',
      '/campaigns/$id',
      body: {
        if (subject != null) 'subject': subject,
        if (body != null) 'body': body,
      },
      timeout: const Duration(seconds: 20),
      errorLabel: 'Template sync failed',
    );
    _changesController.add(null);
  }

  /// Updates a paused/scheduled campaign's metadata & remaining jobs without losing sent progress.
  static Future<void> updatePausedCampaign(ScheduledEmail email) async {
    final startLocal = parseScheduleDateTime(email.scheduledDate, email.scheduledTime) ?? DateTime.now();
    final safeSent = email.sentCount.clamp(0, email.recipients.length);
    final pendingRecipients = email.recipients.skip(safeSent).toList();
    await _sendWorkerRequest(
      'PATCH',
      '/campaigns/${email.id}',
      body: {
        'scheduleName': email.scheduleName,
        'subject': email.subject,
        'body': email.body,
        'scheduledDate': email.scheduledDate,
        'scheduledTime': email.scheduledTime,
        'startAtIso': startLocal.toUtc().toIso8601String(),
        'dailyLimit': email.dailyLimit > 0 ? email.dailyLimit : 40,
        'delayMinutes': email.delayMinutes,
        'forceWeekend': email.forceWeekend,
        'timezoneOffsetMinutes': startLocal.timeZoneOffset.inMinutes,
        'recipients': email.recipients,
        'pendingRecipients': pendingRecipients,
      },
      timeout: const Duration(seconds: 30),
      errorLabel: 'Update failed',
    );
    _changesController.add(null);
  }

  static Future<Map<String, dynamic>> resumeCampaign(String id, {bool forceWeekend = false}) async {
    final data = await _sendWorkerRequest(
      'POST',
      '/campaigns/$id/resume',
      body: {
        'forceWeekend': forceWeekend,
        'timezoneOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      },
      errorLabel: 'Resume failed',
    );
    _changesController.add(null);
    return data;
  }

  static Future<void> deleteCampaign(String id) async {
    await _sendWorkerRequest('DELETE', '/campaigns/$id', errorLabel: 'Delete failed');
    _changesController.add(null);
  }

  /// Triggers immediate Worker dispatch for due jobs and refreshes listeners if any were claimed.
  static Future<Map<String, dynamic>> triggerTick() async {
    final data = await _sendWorkerRequest(
      'POST',
      '/tick',
      timeout: const Duration(seconds: 20),
      errorLabel: 'Tick failed',
    );
    if ((data['claimed'] ?? 0) is int && (data['claimed'] as int) > 0) {
      _changesController.add(null);
    }
    return data;
  }

  /// Fetches this device's campaigns + nested recipient job statuses from Supabase REST.
  static Future<List<ScheduledEmail>> fetchCampaigns() async {
    final deviceId = await StorageService.getDeviceId();
    const baseSelect =
        '?select=id,schedule_name,sender_email,type,subject,body,daily_limit,delay_minutes,'
        'total_count,sent_count,failed_count,status,force_weekend,queued_after,'
        'pdf_name,scheduled_date,scheduled_time,merge_meta,created_at,updated_at,'
        'email_jobs(recipient_email,status,error_message,send_at,sent_at)';

    final filteredUri = Uri.parse(
      '${AppConfig.supabaseUrl}/rest/v1/campaigns$baseSelect'
      '&device_id=eq.${Uri.encodeComponent(deviceId)}'
      '&email_jobs.order=send_at.asc'
      '&order=created_at.desc',
    );
    var res = await _client.get(filteredUri, headers: _supabaseHeaders).timeout(const Duration(seconds: 15));
    var usedFallback = false;
    if (res.statusCode == 400 && res.body.contains('device_id')) {
      usedFallback = true;
      final fallbackUri = Uri.parse(
        '${AppConfig.supabaseUrl}/rest/v1/campaigns$baseSelect'
        '&email_jobs.order=send_at.asc'
        '&order=created_at.desc',
      );
      res = await _client.get(fallbackUri, headers: _supabaseHeaders).timeout(const Duration(seconds: 15));
    }
    if (res.statusCode != 200) {
      throw Exception('Failed to load campaigns (${res.statusCode}): ${res.body}');
    }
    final rows = (jsonDecode(res.body) as List<dynamic>).where((row) {
      if (!usedFallback) return true;
      final meta = (row as Map<String, dynamic>)['merge_meta'];
      return meta is Map && meta['deviceId']?.toString() == deviceId;
    });
    final list = rows.map((row) => _mapCampaignRow(row as Map<String, dynamic>)).toList();
    cachedCampaigns = list;
    unawaited(SharedPreferences.getInstance().then(
      (p) => p.setString(_cacheCampaignsKey, jsonEncode(list.map((e) => e.toMap()).toList())),
    ).catchError((_) => false));
    return list;
  }

  /// Fetches today's (since local 12:00 AM) per-sender sent counts for senders on this device.
  static Future<Map<String, int>> fetchDailyLimits() async {
    final localSenders = (await StorageService.getSenderEmails())
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (localSenders.isEmpty) return {};

    final now = DateTime.now();
    final nowUtc = now.toUtc();
    final todayDmy = DateHelpers.todayDmy();
    final sameUtcCalendarDay =
        nowUtc.year == now.year && nowUtc.month == now.month && nowUtc.day == now.day;
    final todayUtcIso = nowUtc.toIso8601String().substring(0, 10);
    final localMidnightUtcIso =
        DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
    final inFilter = localSenders.map((s) => '"${s.replaceAll('"', '')}"').join(',');
    final jobsUri = Uri.parse(
      '${AppConfig.supabaseUrl}/rest/v1/email_jobs'
      '?select=sender_email'
      '&status=eq.sent'
      '&sent_at=gte.${Uri.encodeComponent(localMidnightUtcIso)}'
      '&sender_email=in.(${Uri.encodeComponent(inFilter)})',
    );
    final usageUri = Uri.parse(
      '${AppConfig.supabaseUrl}/rest/v1/daily_usage'
      '?select=sender_email,sent_count'
      '&usage_date=eq.$todayUtcIso'
      '&sender_email=in.(${Uri.encodeComponent(inFilter)})',
    );

    final (jobsRes, usageRes, localHistory) = await (
      _client.get(jobsUri, headers: _supabaseHeaders).timeout(const Duration(seconds: 15)),
      sameUtcCalendarDay
          ? _client.get(usageUri, headers: _supabaseHeaders).timeout(const Duration(seconds: 15)).catchError((_) => http.Response('[]', 200))
          : Future.value(http.Response('[]', 200)),
      StorageService.getDailyLimitsHistory(),
    ).wait;

    if (jobsRes.statusCode != 200) {
      throw Exception('Failed to load daily usage (${jobsRes.statusCode}): ${jobsRes.body}');
    }
    final result = <String, int>{for (final s in localSenders) s: 0};
    for (final item in jsonDecode(jobsRes.body) as List<dynamic>) {
      final map = item as Map<String, dynamic>;
      final sender = (map['sender_email'] ?? '').toString().trim().toLowerCase();
      if (sender.isNotEmpty) {
        result[sender] = (result[sender] ?? 0) + 1;
      }
    }
    if (usageRes.statusCode == 200) {
      for (final item in jsonDecode(usageRes.body) as List<dynamic>) {
        final map = item as Map<String, dynamic>;
        final sender = (map['sender_email'] ?? '').toString().trim().toLowerCase();
        final cnt = (map['sent_count'] as num?)?.toInt() ?? 0;
        if (sender.isNotEmpty && cnt > (result[sender] ?? 0)) {
          result[sender] = cnt;
        }
      }
    }
    // Preserve today's locally recorded max (ignoring corrupted >50 values from earlier cache).
    final localToday = localHistory[todayDmy] ?? const {};
    for (final e in localToday.entries) {
      final key = e.key.trim().toLowerCase();
      if (e.value > 50) continue;
      if (result.containsKey(key) && e.value > (result[key] ?? 0)) {
        result[key] = e.value;
      }
    }
    if (result.isNotEmpty) {
      await StorageService.saveDailyLimitsSnapshot(todayDmy, result);
    }
    cachedDailyLimits = Map<String, int>.from(result);
    unawaited(SharedPreferences.getInstance().then(
      (p) => p.setString(_cacheLimitsKey, jsonEncode(result)),
    ).catchError((_) => false));
    return result;
  }

  /// Computes total used/reserved emails per `dd/MM/yyyy` for [senderEmail] across
  /// active/completed campaigns (`sent`, `inProcess`, `pending` jobs).
  static Map<String, int> computeSenderReservedByDate(
    List<ScheduledEmail> campaigns,
    String senderEmail, {
    String? excludeCampaignId,
  }) {
    final target = senderEmail.trim().toLowerCase();
    final counts = <String, int>{};
    if (target.isEmpty) return counts;
    for (final c in campaigns) {
      if (excludeCampaignId != null && c.id == excludeCampaignId) continue;
      if (c.senderEmail.trim().toLowerCase() != target) continue;
      if (c.status == 'Paused') continue;
      for (final r in c.recipients) {
        final st = c.recipientStatuses[r] ?? '';
        if (st.startsWith('failed')) continue;
        final dt = c.recipientSendTimes[r] ?? c.scheduledSendTimes[r];
        final dmy = dt != null ? DateHelpers.formatDmy(dt) : c.scheduledDate;
        if (dmy.isNotEmpty) {
          counts[dmy] = (counts[dmy] ?? 0) + 1;
        }
      }
    }
    return counts;
  }

  /// Computes `dd/MM/yyyy -> { senderEmail: count }` for all upcoming/scheduled jobs.
  static Map<String, Map<String, int>> computeUpcomingReservedByDate(
    List<ScheduledEmail> campaigns,
  ) {
    final today = DateHelpers.parseDmy(DateHelpers.todayDmy());
    final out = <String, Map<String, int>>{};
    for (final c in campaigns) {
      if (c.status == 'Paused' || c.status == 'Success') continue;
      final sender = c.senderEmail.trim().toLowerCase();
      if (sender.isEmpty) continue;
      for (final r in c.recipients) {
        final st = c.recipientStatuses[r] ?? '';
        if (st == 'sent' || st.startsWith('failed')) continue;
        final dt = c.recipientSendTimes[r] ?? c.scheduledSendTimes[r];
        final dmy = dt != null ? DateHelpers.formatDmy(dt) : c.scheduledDate;
        final parsed = DateHelpers.parseDmy(dmy);
        if (dmy.isEmpty || (today != null && parsed != null && parsed.isBefore(today))) {
          continue;
        }
        final dayMap = out.putIfAbsent(dmy, () => <String, int>{});
        dayMap[sender] = (dayMap[sender] ?? 0) + 1;
      }
    }
    return out;
  }

  /// Builds a day-by-day schedule breakdown for multi-day PDF campaigns, using real
  /// `sent_at` timestamps for sent recipients and leaving pending times blank until sent.
  static List<MultiDayPlanDay> buildMultiDayPlan(
    ScheduledEmail email, {
    Map<String, int> reservedByDate = const {},
    int maxDailyPerSender = 50,
  }) {
    final dailyLimit = (email.dailyLimit > 0 ? email.dailyLimit : 40).clamp(1, maxDailyPerSender);
    final skipWeekends = !email.forceWeekend && email.type != 'Single';
    final byDate = <String, List<MultiDayPlanItem>>{};

    if (email.recipientStatuses.isNotEmpty || email.recipientSendTimes.isNotEmpty) {
      final unsent = <String>[];
      for (final r in email.recipients) {
        final st = email.recipientStatuses[r] ?? 'pending';
        final dt = st == 'sent' ? email.recipientSendTimes[r] : null;
        if (st == 'sent' && dt != null) {
          final dmy = DateHelpers.formatDmy(dt);
          byDate.putIfAbsent(dmy, () => []).add(
                MultiDayPlanItem(email: r, sendAt: dt, status: st),
              );
        } else {
          unsent.add(r);
        }
      }

      if (unsent.isNotEmpty) {
        final baseStart = email.nextSendAt ??
            parseScheduleDateTime(email.scheduledDate, email.scheduledTime) ??
            DateTime.now();
        final now = DateTime.now();
        var cursor = baseStart.isBefore(now) ? DateTime(now.year, now.month, now.day) : DateTime(baseStart.year, baseStart.month, baseStart.day);
        var idx = 0;
        while (idx < unsent.length) {
          if (skipWeekends && (cursor.weekday == DateTime.saturday || cursor.weekday == DateTime.sunday)) {
            cursor = cursor.add(const Duration(days: 1));
            continue;
          }
          final dmy = DateHelpers.formatDmy(cursor);
          final sentOnDay = byDate[dmy]?.length ?? 0;
          final alreadyUsed = reservedByDate[dmy] ?? sentOnDay;
          final effectiveUsed = alreadyUsed > sentOnDay ? alreadyUsed : sentOnDay;
          final cap = (dailyLimit - sentOnDay).clamp(0, (maxDailyPerSender - effectiveUsed).clamp(0, dailyLimit));
          final list = byDate.putIfAbsent(dmy, () => []);
          for (int slot = 0; slot < cap && idx < unsent.length; slot++) {
            final r = unsent[idx++];
            list.add(MultiDayPlanItem(
              email: r,
              sendAt: null,
              status: email.recipientStatuses[r] ?? 'pending',
            ));
          }
          cursor = cursor.add(const Duration(days: 1));
        }
      }

      final sortedKeys = byDate.keys.toList()
        ..sort((a, b) {
          final da = DateHelpers.parseDmy(a);
          final db = DateHelpers.parseDmy(b);
          if (da == null || db == null) return a.compareTo(b);
          return da.compareTo(db);
        });
      return [
        for (int i = 0; i < sortedKeys.length; i++)
          MultiDayPlanDay(
            dayNumber: i + 1,
            dateDmy: sortedKeys[i],
            items: byDate[sortedKeys[i]]!
              ..sort((x, y) {
                if (x.sendAt != null && y.sendAt != null) return x.sendAt!.compareTo(y.sendAt!);
                if (x.sendAt != null) return -1;
                if (y.sendAt != null) return 1;
                return 0;
              }),
          ),
      ];
    }

    final startDt = parseScheduleDateTime(email.scheduledDate, email.scheduledTime) ?? DateTime.now();
    var dayStart = startDt;
    final days = <MultiDayPlanDay>[];
    var idx = 0;
    var dayNum = 1;

    while (idx < email.recipients.length) {
      if (skipWeekends &&
          (dayStart.weekday == DateTime.saturday || dayStart.weekday == DateTime.sunday)) {
        dayStart = dayStart.add(const Duration(days: 1));
        continue;
      }
      final dmy = DateHelpers.formatDmy(dayStart);
      final alreadyUsed = reservedByDate[dmy] ?? 0;
      final cap = (maxDailyPerSender - alreadyUsed).clamp(0, dailyLimit);
      final items = <MultiDayPlanItem>[];
      for (int slot = 0; slot < cap && idx < email.recipients.length; slot++) {
        items.add(MultiDayPlanItem(email: email.recipients[idx], sendAt: null, status: 'pending'));
        idx++;
      }
      if (items.isNotEmpty) {
        days.add(MultiDayPlanDay(dayNumber: dayNum++, dateDmy: dmy, items: items));
      }
      dayStart = dayStart.add(const Duration(days: 1));
    }
    return days;
  }

  static ScheduledEmail _mapCampaignRow(Map<String, dynamic> row) {
    final rawType = (row['type'] ?? 'Single').toString();
    final isMerged = rawType == 'Merged';
    final total = (row['total_count'] as num?)?.toInt() ?? 0;
    final sent = (row['sent_count'] as num?)?.toInt() ?? 0;
    final dailyLimit = (row['daily_limit'] as num?)?.toInt() ?? 50;
    final rawStatus = (row['status'] ?? 'Scheduled').toString();

    final jobs = (row['email_jobs'] as List<dynamic>?) ?? const [];
    final recipients = <String>[];
    final statuses = <String, String>{};
    final sendTimes = <String, DateTime>{};
    final scheduledTimes = <String, DateTime>{};
    DateTime? nextSendAt;
    DateTime? latestSentAt;
    for (final j in jobs) {
      final jm = j as Map<String, dynamic>;
      final email = (jm['recipient_email'] ?? '').toString();
      if (email.isEmpty) continue;
      recipients.add(email);
      final js = (jm['status'] ?? 'pending').toString();
      final scheduledDt = DateTime.tryParse((jm['send_at'] ?? '').toString())?.toLocal();
      if (scheduledDt != null) scheduledTimes[email] = scheduledDt;
      final sentDt = DateTime.tryParse((jm['sent_at'] ?? '').toString())?.toLocal();
      if (sentDt != null && (latestSentAt == null || sentDt.isAfter(latestSentAt))) {
        latestSentAt = sentDt;
      }
      if (js == 'sending') {
        statuses[email] = 'inProcess';
      } else if (js == 'failed') {
        final err = (jm['error_message'] ?? '').toString();
        statuses[email] = err.isNotEmpty ? 'failed ($err)' : 'failed';
      } else if (js == 'sent') {
        statuses[email] = 'sent';
        final exact = sentDt ?? scheduledDt;
        if (exact != null) sendTimes[email] = exact;
      } else {
        statuses[email] = 'pending';
        if (scheduledDt != null) {
          nextSendAt ??= scheduledDt;
        }
      }
    }

    String uiStatus = rawStatus;
    if (rawStatus == 'Completed') {
      uiStatus = 'Success';
    } else if (rawStatus == 'Running') {
      final now = DateTime.now();
      final isNextFutureDay = nextSendAt != null &&
          DateTime(nextSendAt.year, nextSendAt.month, nextSendAt.day)
              .isAfter(DateTime(now.year, now.month, now.day));
      if (isMerged || rawType == 'PDF') {
        final day = dailyLimit > 0 ? (sent / dailyLimit).ceil().clamp(1, 999) : 1;
        if (isNextFutureDay && sent > 0) {
          uiStatus = '${isMerged ? 'Merge ' : ''}Day $day Done • Next ${DateHelpers.formatShortDateTime(nextSendAt)}';
        } else {
          uiStatus = '${isMerged ? 'Merge ' : ''}Day $day: $sent/$total sent';
        }
      } else {
        uiStatus = 'Doing it... ($sent/$total)';
      }
    }

    final mergeMeta = row['merge_meta'] as Map<String, dynamic>?;
    final createdAtIso = (row['created_at'] ?? '').toString();
    final parsedCreated = DateTime.tryParse(createdAtIso)?.toLocal();
    final createdAtStr = parsedCreated != null ? DateHelpers.formatDmy(parsedCreated) : null;
    final completedAt = rawStatus == 'Completed'
        ? (latestSentAt ?? DateTime.tryParse((row['updated_at'] ?? '').toString())?.toLocal())
        : null;

    return ScheduledEmail(
      id: (row['id'] ?? '').toString(),
      senderEmail: (row['sender_email'] ?? '').toString(),
      type: isMerged ? 'PDF' : rawType,
      recipients: recipients,
      subject: (row['subject'] ?? '').toString(),
      body: (row['body'] ?? '').toString(),
      scheduledDate: (row['scheduled_date'] ?? createdAtStr ?? '').toString(),
      scheduledTime: (row['scheduled_time'] ?? '12:00 PM').toString(),
      status: uiStatus,
      scheduleName: row['schedule_name']?.toString(),
      sentCount: sent,
      dailyLimit: dailyLimit,
      createdAt: createdAtStr,
      pdfName: row['pdf_name']?.toString(),
      recipientStatuses: statuses,
      recipientSendTimes: sendTimes,
      scheduledSendTimes: scheduledTimes,
      isMerged: isMerged,
      subjectTemplateName: mergeMeta?['subjectTemplateName']?.toString(),
      bodyTemplateName: mergeMeta?['bodyTemplateName']?.toString(),
      resentAt: mergeMeta?['resentAt']?.toString(),
      mergedSourceIds: mergeMeta?['mergedSourceIds'] != null
          ? List<String>.from(mergeMeta!['mergedSourceIds'] as List)
          : [],
      mergeContributions: mergeMeta?['mergeContributions'] != null
          ? (mergeMeta!['mergeContributions'] as Map).map(
              (k, v) => MapEntry(k.toString(), (v as num).toInt()),
            )
          : {},
      mergeSourceNames: mergeMeta?['mergeSourceNames'] != null
          ? Map<String, String>.from(mergeMeta!['mergeSourceNames'] as Map)
          : {},
      queuedAfter: row['queued_after']?.toString(),
      forceWeekend: row['force_weekend'] == true,
      delayMinutes: (mergeMeta?['delayMinutes'] as num?)?.toInt() ?? (row['delay_minutes'] as num?)?.toInt() ?? 0,
      nextSendAt: nextSendAt,
      completedAt: completedAt,
    );
  }

  /// Opens a Supabase Realtime WebSocket subscription for live UI updates.
  static Future<void> startRealtime() async {
    _realtimeWanted = true;
    cloudStatus.value = CloudStatus.connecting;
    unawaited(verifyCloudConnection());
    _healthPollTimer?.cancel();
    _healthPollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_realtimeWanted) unawaited(verifyCloudConnection());
    });
    if (!kIsWeb) {
      await _connectSocket();
    }
  }

  static Future<void> stopRealtime() async {
    _realtimeWanted = false;
    _healthPollTimer?.cancel();
    _heartbeatTimer?.cancel();
    _reconnectTimer?.cancel();
    _realtimeDebounce?.cancel();
    await _socket?.close();
    _socket = null;
  }

  static Future<void> _connectSocket() async {
    if (!_realtimeWanted || kIsWeb) return;
    _heartbeatTimer?.cancel();
    _reconnectTimer?.cancel();

    try {
      await _socket?.close();
      final wsBase = AppConfig.supabaseUrl
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');
      final wsUrl =
          '$wsBase/realtime/v1/websocket?apikey=${Uri.encodeComponent(AppConfig.supabaseAnonKey)}&vsn=1.0.0';

      final socket = await WebSocket.connect(wsUrl);
      _socket = socket;

      socket.add(jsonEncode({
        'topic': 'realtime:mailflow',
        'event': 'phx_join',
        'payload': {
          'access_token': AppConfig.supabaseAnonKey,
          'config': {
            'postgres_changes': [
              {'event': '*', 'schema': 'public', 'table': 'campaigns'},
              {'event': '*', 'schema': 'public', 'table': 'email_jobs'},
              {'event': '*', 'schema': 'public', 'table': 'daily_usage'},
            ],
          },
        },
        'ref': '${_refCounter++}',
      }));

      _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _socket?.add(jsonEncode({
            'topic': 'phoenix',
            'event': 'heartbeat',
            'payload': {},
            'ref': '${_refCounter++}',
          }));
        } catch (_) {}
      });

      socket.listen(
        (raw) {
          try {
            final msg = jsonDecode(raw.toString()) as Map<String, dynamic>;
            final event = msg['event'];
            if (event == 'phx_reply' && msg['payload']?['status'] == 'ok') {
              final wasOffline = cloudStatus.value == CloudStatus.offline;
              lastCloudError = null;
              cloudStatus.value = lastLatencyMs > 1800 ? CloudStatus.slow : CloudStatus.connected;
              if (wasOffline) {
                unawaited(triggerTick().catchError((_) => <String, dynamic>{}));
              }
            } else if (event == 'postgres_changes') {
              cloudStatus.value = lastLatencyMs > 1800 ? CloudStatus.slow : CloudStatus.connected;
              _realtimeDebounce?.cancel();
              _realtimeDebounce = Timer(const Duration(milliseconds: 120), () {
                _changesController.add(null);
              });
            }
          } catch (_) {}
        },
        onDone: _scheduleReconnect,
        onError: (_) => _scheduleReconnect(),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  static void _scheduleReconnect() {
    _heartbeatTimer?.cancel();
    if (!_realtimeWanted) return;
    if (cloudStatus.value != CloudStatus.offline) {
      cloudStatus.value = CloudStatus.connecting;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      _connectSocket();
    });
  }

  /// Sends user feedback to the backend `/feedback` endpoint (admin copy + user thank-you email).
  static Future<void> submitFeedback({
    required String userName,
    required String userEmail,
    required String category,
    required String message,
    int rating = 5,
    String appVersion = '',
    String deviceInfo = '',
  }) async {
    final uri = Uri.parse('${AppConfig.backendApiUrl}/feedback');
    try {
      final res = await _client
          .post(
            uri,
            headers: _workerHeaders,
            body: jsonEncode({
              'userName': userName.trim(),
              'userEmail': userEmail.trim(),
              'category': category.trim(),
              'rating': rating,
              'message': message.trim(),
              'appVersion': appVersion,
              'deviceInfo': deviceInfo,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        String rawMsg = '';
        try {
          final decoded = jsonDecode(res.body);
          if (decoded is Map && decoded['error'] != null) {
            rawMsg = decoded['error'].toString();
          }
        } catch (_) {}
        final low = rawMsg.toLowerCase();
        if (low.contains('missing') ||
            low.contains('not configured') ||
            low.contains('apps_script') ||
            low.contains('env') ||
            res.statusCode >= 500) {
          throw Exception('Feedback service is temporarily unavailable. Please try again shortly.');
        }
        if (rawMsg.isNotEmpty) {
          throw Exception(rawMsg);
        }
        throw Exception('Could not send feedback right now. Please try again.');
      }
    } on TimeoutException {
      throw Exception('Request timed out. Please check your internet connection and try again.');
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      final low = msg.toLowerCase();
      if (low.contains('socketexception') ||
          low.contains('clientexception') ||
          low.contains('failed host lookup') ||
          low.contains('connection')) {
        throw Exception('No internet connection. Please check your network and try again.');
      }
      rethrow;
    }
  }
}
