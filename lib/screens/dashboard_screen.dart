import 'dart:io';
import 'dart:async';
import 'dart:math' show min;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import '../models/scheduled_email.dart';
import '../services/app_config.dart';
import '../services/backend_service.dart';
import '../services/background_sync_service.dart';
import '../services/storage_service.dart';
import '../utils/date_helpers.dart';
import '../utils/date_input_formatter.dart';
import '../utils/time_input_formatter.dart';
import '../utils/pdf_parser.dart';
import '../theme/app_theme.dart';
import 'app_settings_screen.dart';
import 'settings_screen.dart';
import 'email_limit_screen.dart';
import '../models/template_item.dart';
import '../widgets/glass_widgets.dart';
import '../widgets/html_preview_widget.dart';
import '../widgets/multi_day_plan_dialog.dart';
import '../widgets/update_dialog.dart';
import '../services/update_service.dart';
import '../services/notification_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
//  DASHBOARD SCREEN
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  List<ScheduledEmail> _history = [];
  List<ScheduledEmail> _drafts = [];
  int _selectedTab = 0; // 0: Ongoing, 1: Completed, 2: Drafts
  int _tabSlideDir = 1;
  bool _isLoading = true;
  int _totalDailySent = 0;
  String _typeFilter = 'All'; // All | Single | Multiple | PDF | Resend | MultiDay
  String _dateFilter = 'All Dates';
  String _timeFilter = 'Any Time'; // Any Time | Morning | Afternoon | Evening | Night
  bool _isFiltering = false;
  Timer? _filterSpinnerTimer;

  Timer? _refreshTimer;
  Timer? _countdownTimer;
  Timer? _alertDismissTimer;
  StreamSubscription<void>? _realtimeSub;
  StreamSubscription<String>? _notifTapSub;
  final ValueNotifier<List<ScheduledEmail>> _historyNotifier =
      ValueNotifier<List<ScheduledEmail>>([]);
  final ValueNotifier<DateTime> _nowNotifier = ValueNotifier<DateTime>(DateTime.now());
  final Set<String> _preStartNotifiedIds = {};
  final Set<String> _busyCampaignIds = {};
  DateTime? _lastTickDispatchAt;
  String? _pendingLaunchCampaignId;
  String? _openDetailsCampaignId;
  bool _updateDialogOpen = false;
  DateTime? _lastUpdateCheckAt;
  Timer? _updateCheckTimer;
  Timer? _midnightResetTimer;
  String? _lastNotifiedVersion;
  String? _lastPopupShownVersion;
  UpdateCheckResult? _latestUpdateResult;
  CampaignNotificationEvent? _latestAlert;
  String _currentVersion = '1.0.0';
  bool _hasUpdate = false;
  bool _isCheckingUpdate = false;
  bool _showUpdateCheckTick = false;
  String? _latestVersion;
  bool _bannerDismissed = false;
  static final ValueNotifier<bool> initialSyncNotifier = ValueNotifier<bool>(true);
  bool _checkedLaunchCompletions = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pendingLaunchCampaignId = NotificationService.consumeInitialCampaignId();
    _notifTapSub = NotificationService.onNotificationTap.listen(_openCampaignById);
    if (BackendService.cachedCampaigns != null) {
      _history = List<ScheduledEmail>.from(BackendService.cachedCampaigns!);
      _totalDailySent = (BackendService.cachedDailyLimits ?? const <String, int>{})
          .values
          .fold<int>(0, (s, v) => s + v);
      _isLoading = false;
    } else {
      unawaited(_seedFromDiskCache());
    }
    _checkPermissions();
    _loadDrafts();
    _loadHistory();
    _initVersionAndCheckUpdate();
    _realtimeSub = BackendService.onDataChanged.listen((_) => _loadHistory());
    _refreshTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      _loadHistory();
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) => _onSecondTick());
    _updateCheckTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      _initVersionAndCheckUpdate();
    });
    _scheduleMidnightReset();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      VideoPreloader.warmAll();
      unawaited(StorageService.getTemplates());
      if (mounted) {
        precacheImage(const AssetImage('assets/icons/email_pending.gif'), context);
        precacheImage(const AssetImage('assets/icons/email_ongoing.gif'), context);
        precacheImage(const AssetImage('assets/icons/email_completed.gif'), context);
      }
    });
  }

  void _scheduleMidnightReset() {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1, 0, 0, 1);
    _midnightResetTimer?.cancel();
    _midnightResetTimer = Timer(midnight.difference(now), () {
      if (mounted) {
        setState(() => _totalDailySent = 0);
        unawaited(BackendService.fetchDailyLimits().catchError((_) => <String, int>{}));
        _loadHistory();
        _scheduleMidnightReset();
      }
    });
  }

  void _onSecondTick() {
    if (!mounted || _history.isEmpty) return;
    final now = DateTime.now();
    bool hasLiveWork = false;
    bool shouldDispatch = false;

    for (final item in _history) {
      if (SendNotificationMonitor.isActiveStatus(item.status) &&
          !SendNotificationMonitor.isWaitingNextDay(item)) {
        hasLiveWork = true;
        final nextAt = item.nextSendAt;
        final nextSec = nextAt != null ? nextAt.difference(now).inSeconds : null;
        if (nextSec != null && nextSec <= 0) {
          shouldDispatch = true;
        } else if (now.second % 10 == 0) {
          shouldDispatch = true;
        }
      } else if (item.status == 'Scheduled') {
        final startDt = BackendService.parseScheduleDateTime(item.scheduledDate, item.scheduledTime);
        if (startDt != null) {
          final diffSec = startDt.difference(now).inSeconds;
          if (diffSec <= 60 && diffSec > 0) {
            hasLiveWork = true;
            final isFirst = _preStartNotifiedIds.add(item.id);
            NotificationService.showPreStartCountdownNotification(
              item,
              diffSec,
              silent: !isFirst,
            );
          } else if (diffSec <= 0 && diffSec >= -120) {
            hasLiveWork = true;
            shouldDispatch = true;
          }
        }
      }
    }

    if (hasLiveWork) {
      _nowNotifier.value = now;
      if (now.second % 3 == 0) {
        _loadHistory();
      }
      if (shouldDispatch) {
        final last = _lastTickDispatchAt;
        if (last == null || now.difference(last).inSeconds >= 4) {
          _lastTickDispatchAt = now;
          BackendService.triggerTick().catchError((_) => <String, dynamic>{});
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      return;
    }
    if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        FocusManager.instance.primaryFocus?.unfocus();
        SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      });
      BackendService.verifyCloudConnection();
      _loadHistory();
      final last = _lastUpdateCheckAt;
      if (last == null || DateTime.now().difference(last) > const Duration(minutes: 2)) {
        _initVersionAndCheckUpdate();
      }
    }
  }

  Future<void> _initVersionAndCheckUpdate() async {
    _lastUpdateCheckAt = DateTime.now();
    if (mounted) setState(() => _isCheckingUpdate = true);
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _currentVersion = info.version);
    } catch (_) {}

    final result = await UpdateService.checkForUpdates(forceRefresh: true);
    if (!mounted) return;
    _latestUpdateResult = result;
    if (result.hasUpdate && result.latestRelease != null) {
      final ver = result.latestRelease!.version;
      setState(() {
        _isCheckingUpdate = false;
        _showUpdateCheckTick = false;
        _hasUpdate = true;
        _latestVersion = ver;
        _bannerDismissed = false;
      });
      if (_lastNotifiedVersion != ver) {
        _lastNotifiedVersion = ver;
        NotificationService.showUpdateNotification(
          newVersion: ver,
          body: 'MailFlow v$ver is now ready. Tap to download & install.',
        );
      }

      if (mounted && _lastPopupShownVersion != ver && !_updateDialogOpen) {
        _lastPopupShownVersion = ver;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showUpdatePopup(result: result);
        });
      }
    } else {
      final upToDate = result.errorMessage == null;
      setState(() {
        _isCheckingUpdate = false;
        _hasUpdate = false;
        _showUpdateCheckTick = upToDate;
      });
      if (upToDate) {
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) setState(() => _showUpdateCheckTick = false);
        });
      }
    }
  }

  Future<void> _showUpdatePopup({
    UpdateCheckResult? result,
    bool markDismissedOnClose = false,
  }) async {
    if (_updateDialogOpen || !mounted) return;
    _updateDialogOpen = true;
    try {
      await UpdateDialog.show(context, initialResult: result ?? _latestUpdateResult);
      final ver = (result ?? _latestUpdateResult)?.latestRelease?.version;
      if (markDismissedOnClose && ver != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('dismissed_update_version', ver);
      }
    } finally {
      _updateDialogOpen = false;
    }
  }

  Future<void> _checkPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }
    if (await Permission.scheduleExactAlarm.isDenied) {
      await Permission.scheduleExactAlarm.request();
    }
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('battery_opt_prompted') != true &&
        await Permission.ignoreBatteryOptimizations.isDenied) {
      await prefs.setBool('battery_opt_prompted', true);
      await Permission.ignoreBatteryOptimizations.request();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeSub?.cancel();
    _notifTapSub?.cancel();
    _refreshTimer?.cancel();
    _countdownTimer?.cancel();
    _filterSpinnerTimer?.cancel();
    _updateCheckTimer?.cancel();
    _midnightResetTimer?.cancel();
    _alertDismissTimer?.cancel();
    _historyNotifier.dispose();
    _nowNotifier.dispose();
    super.dispose();
  }

  void _openCampaignById(String campaignId) async {
    if (!mounted) return;
    if (campaignId == NotificationService.updatePayload) {
      await _showUpdatePopup();
      return;
    }
    if (_openDetailsCampaignId == campaignId) return;
    var match = _history.where((e) => e.id == campaignId).firstOrNull;
    if (match == null) {
      await _loadHistory();
      if (!mounted) return;
      match = _history.where((e) => e.id == campaignId).firstOrNull;
    }
    if (match != null) {
      _showEmailDetails(match);
    }
  }

  Future<void> _applyLoadedHistory(List<ScheduledEmail> history, int totalSent) async {
    initialSyncNotifier.value = false;
    _historyNotifier.value = history;
    // Remove stale local drafts that already exist in Ongoing/Completed schedules.
    final activeNames = history
        .map((e) => e.scheduleName?.trim().toLowerCase() ?? '')
        .where((n) => n.isNotEmpty)
        .toSet();
    if (activeNames.isNotEmpty && _drafts.isNotEmpty) {
      final stale = _drafts
          .where((d) => activeNames.contains(d.scheduleName?.trim().toLowerCase() ?? ''))
          .toList();
      for (final d in stale) {
        await StorageService.deleteDraft(d.id);
      }
      if (stale.isNotEmpty) {
        _drafts = _drafts
            .where((d) => !activeNames.contains(d.scheduleName?.trim().toLowerCase() ?? ''))
            .toList();
      }
    }
    final events = await NotificationService.handleSnapshot(history);
    if (!mounted) return;
    setState(() {
      _history = history;
      _totalDailySent = totalSent;
      _isLoading = false;
      if (events.isNotEmpty) {
        _latestAlert = events.last;
      }
    });
    if (events.isNotEmpty) {
      _alertDismissTimer?.cancel();
      _alertDismissTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _latestAlert = null);
      });
    }
    if (!_checkedLaunchCompletions) {
      _checkedLaunchCompletions = true;
      unawaited(_checkTodayCompletedSummary(history));
    }
    if (_pendingLaunchCampaignId != null) {
      final targetId = _pendingLaunchCampaignId!;
      _pendingLaunchCampaignId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openCampaignById(targetId));
    }
    for (final item in history) {
      if (item.status == 'Scheduled') {
        unawaited(BackgroundSyncService.scheduleCampaignWake(item));
      }
    }
  }

  Future<void> _checkTodayCompletedSummary(List<ScheduledEmail> history) async {
    final todayStr = DateHelpers.todayDmy();
    final prefs = await SharedPreferences.getInstance();
    final shownIds = (prefs.getStringList('shown_completion_popup_ids') ?? const <String>[]).toSet();
    final completedToday = <({ScheduledEmail email, String dayNote})>[];

    for (final item in history) {
      if (item.status == 'Success') {
        final key = '${item.id}_done';
        if (shownIds.contains(key)) continue;
        final isToday = item.completedAt != null
            ? DateHelpers.formatDmy(item.completedAt!) == todayStr
            : item.scheduledDate.replaceAll('-', '/') == todayStr;
        if (isToday) {
          completedToday.add((email: item, dayNote: 'Completed (${item.sentCount}/${item.recipients.length})'));
        }
      } else if (item.type == 'PDF' && item.dailyLimit > 0 && item.recipients.length > item.dailyLimit) {
        final days = BackendService.buildMultiDayPlan(item);
        for (final d in days) {
          if (d.dateDmy == todayStr && d.items.isNotEmpty && d.sentCount >= d.items.length) {
            final key = '${item.id}_day${d.dayNumber}';
            if (!shownIds.contains(key)) {
              final remainingDays = days.where((x) => x.dayNumber > d.dayNumber).length;
              final note = remainingDays > 0
                  ? 'Day ${d.dayNumber} completed • $remainingDays day${remainingDays == 1 ? '' : 's'} remaining'
                  : 'All ${days.length} days completed';
              completedToday.add((email: item, dayNote: note));
            }
          }
        }
      }
    }
    if (completedToday.isEmpty) return;

    final newKeys = completedToday.map((c) {
      if (c.email.status == 'Success') return '${c.email.id}_done';
      final dayMatch = RegExp(r'Day (\d+)').firstMatch(c.dayNote);
      return '${c.email.id}_day${dayMatch?.group(1) ?? todayStr}';
    });
    final updatedIds = {...shownIds, ...newKeys}.toList();
    if (updatedIds.length > 80) {
      updatedIds.removeRange(0, updatedIds.length - 80);
    }
    await prefs.setStringList('shown_completion_popup_ids', updatedIds);
    if (!mounted) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showTodayCompletedSummaryDialog(completedToday);
    });
  }

  void _showTodayCompletedSummaryDialog(List<({ScheduledEmail email, String dayNote})> items) {
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
    showBlurredDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTheme.cardBg(ctx),
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: AppTheme.border(ctx)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 440, maxHeight: MediaQuery.of(ctx).size.height * 0.72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppTheme.successGreen.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.task_alt_rounded, color: AppTheme.successGreen, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            items.length == 1 ? 'Schedule Completed Today' : '${items.length} Schedules Completed Today',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary(ctx),
                            ),
                          ),
                          Text(
                            DateHelpers.todayDmy(),
                            style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(ctx)),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: AppTheme.border(ctx)),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final entry = items[i];
                      final e = entry.email;
                      final title = (e.scheduleName?.trim().isNotEmpty ?? false)
                          ? e.scheduleName!.trim()
                          : (e.subject.trim().isNotEmpty ? e.subject.trim() : e.senderEmail);
                      final doneTime = e.completedAt != null
                          ? DateHelpers.formatTime(e.completedAt!, withSeconds: true)
                          : e.scheduledTime;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceBg(ctx),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.28)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary(ctx),
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppTheme.successGreen.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    entry.dayNote,
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.successGreen,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${e.type} • ${e.senderEmail} • $doneTime',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11.5,
                                color: AppTheme.textSecondary(ctx),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text(
                      'Got It',
                      style: TextStyle(fontFamily: 'Outfit', fontSize: 14.5, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _loadDrafts() async {
    final drafts = await StorageService.getDrafts();
    if (mounted) setState(() => _drafts = drafts);
  }

  Future<void> _deleteDraft(ScheduledEmail draft) async {
    final label = (draft.scheduleName != null && draft.scheduleName!.trim().isNotEmpty)
        ? draft.scheduleName!.trim()
        : (draft.subject.trim().isNotEmpty ? draft.subject.trim() : 'this draft');
    final confirm = await showBlurredDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool isDeleting = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Delete Draft?', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.errorRed.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.label_outline_rounded, size: 15, color: AppTheme.errorRed),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          style: const TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: AppTheme.errorRed),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                const Text('Are you sure you want to delete this draft?', style: TextStyle(fontFamily: 'Inter')),
              ],
            ),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            actions: [
              TextButton(
                onPressed: isDeleting ? null : () => Navigator.pop(ctx, false),
                child: const Text('Cancel', style: TextStyle(fontFamily: 'Inter', color: AppTheme.textMid)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.errorRed, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                onPressed: isDeleting
                    ? null
                    : () async {
                        setDialogState(() => isDeleting = true);
                        if (mounted) {
                          setState(() => _drafts.removeWhere((d) => d.id == draft.id));
                        }
                        await StorageService.deleteDraft(draft.id);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      },
                child: isDeleting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Delete', style: TextStyle(fontFamily: 'Inter', color: Colors.white)),
              ),
            ],
          ),
        );
      },
    );
    if (confirm != true) return;
    await _loadDrafts();
  }

  Future<void> _seedFromDiskCache() async {
    await BackendService.warmCacheFromDisk();
    if (!mounted || !_isLoading) return;
    if (BackendService.cachedCampaigns != null) {
      setState(() {
        _history = List<ScheduledEmail>.from(BackendService.cachedCampaigns!);
        _totalDailySent = (BackendService.cachedDailyLimits ?? const <String, int>{})
            .values
            .fold<int>(0, (s, v) => s + v);
        _isLoading = false;
      });
    }
  }

  Future<void> _loadHistory() async {
    try {
      final (history, limitsMap, drafts) = await (
        BackendService.fetchCampaigns(),
        BackendService.fetchDailyLimits(),
        StorageService.getDrafts(),
      ).wait;
      final totalSent = limitsMap.values.fold<int>(0, (sum, val) => sum + val);
      if (mounted) _drafts = drafts;
      await _applyLoadedHistory(history, totalSent);
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openScheduleModal({ScheduledEmail? existingEmail, bool isDraft = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    final existingNames = <String>{
      for (final item in [..._history, ..._drafts])
        if (item.id != existingEmail?.id && (item.scheduleName?.trim().isNotEmpty ?? false))
          item.scheduleName!.trim().toLowerCase(),
    };
    showBlurredBottomSheet(
      context: context,
      builder: (context) => ResponsiveCenter(
        maxWidth: 640,
        child: _ScheduleModal(
          editEmail: existingEmail,
          isDraft: isDraft,
          existingScheduleNames: existingNames,
          existingDrafts: _drafts,
          onDraftChanged: _loadDrafts,
          onOpenDraft: (d) => _openScheduleModal(existingEmail: d, isDraft: true),
        ),
      ),
    ).then((created) {
      FocusManager.instance.primaryFocus?.unfocus();
      _loadDrafts();
      if (created == true && mounted) {
        setState(() => _selectedTab = 0);
        _loadHistory();
      }
    });
  }

  void _openResendModal(ScheduledEmail email) {
    FocusManager.instance.primaryFocus?.unfocus();
    NotificationService.clearCampaignAlertState(email.id);
    showBlurredDialog(
      context: context,
      builder: (context) => _ResendModal(email: email),
    ).then((_) => FocusManager.instance.primaryFocus?.unfocus());
  }

  Future<void> _deleteEmail(ScheduledEmail email) async {
    final label = (email.scheduleName != null && email.scheduleName!.trim().isNotEmpty)
        ? email.scheduleName!.trim()
        : (email.subject.trim().isNotEmpty ? email.subject.trim() : email.senderEmail);
    final bool? confirm = await showBlurredDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool isDeleting = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Delete Schedule?', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.errorRed.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.label_outline_rounded, size: 15, color: AppTheme.errorRed),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          style: const TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: AppTheme.errorRed),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                const Text('If you delete it, the process will be terminated and this info will be unrecoverable.', style: TextStyle(fontFamily: 'Inter')),
              ],
            ),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            actions: [
              TextButton(
                onPressed: isDeleting ? null : () => Navigator.pop(ctx, false),
                child: const Text('Cancel', style: TextStyle(fontFamily: 'Inter', color: AppTheme.textMid)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.errorRed, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                onPressed: isDeleting
                    ? null
                    : () async {
                        setDialogState(() => isDeleting = true);
                        if (mounted) {
                          setState(() {
                            _history.removeWhere((e) => e.id == email.id);
                            _historyNotifier.value = List.of(_history);
                          });
                        }
                        try {
                          await BackgroundSyncService.cancelCampaignWake(email.id);
                          await BackendService.deleteCampaign(email.id);
                        } catch (_) {}
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      },
                child: isDeleting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Delete', style: TextStyle(fontFamily: 'Inter', color: Colors.white)),
              ),
            ],
          ),
        );
      },
    );

    if (confirm != true) return;
    await _loadHistory();
  }

  Future<void> _stopEmail(ScheduledEmail email) async {
    if (_busyCampaignIds.contains(email.id)) return;
    setState(() => _busyCampaignIds.add(email.id));
    final idx = _history.indexWhere((e) => e.id == email.id);
    if (idx != -1 && mounted) {
      setState(() {
        _history[idx] = _history[idx].copyWith(status: 'Paused');
        _historyNotifier.value = List.of(_history);
      });
    }
    try {
      await BackgroundSyncService.cancelCampaignWake(email.id);
      await BackendService.pauseCampaign(email.id);
      await _loadHistory();
    } finally {
      if (mounted) setState(() => _busyCampaignIds.remove(email.id));
    }
  }

  Future<void> _resumeEmail(ScheduledEmail email) async {
    if (_busyCampaignIds.contains(email.id)) return;
    final now = DateTime.now();
    final isTodayWeekend = now.weekday == DateTime.saturday || now.weekday == DateTime.sunday;
    final editedDt = DateHelpers.parseScheduleDateTime(email.scheduledDate, email.scheduledTime);
    final isEditedFutureWeekday =
        editedDt.isAfter(now.add(const Duration(minutes: 1))) &&
        editedDt.weekday != DateTime.saturday &&
        editedDt.weekday != DateTime.sunday;
    if (email.type != 'Single' && isTodayWeekend && !isEditedFutureWeekday) {
      if (mounted) {
        AppTheme.showThemedSnackBar(
          context,
          'Multiple & PDF schedules are paused on weekends (Sat/Sun) until Monday.',
          icon: Icons.weekend_rounded,
          accentColor: AppTheme.warningAmber,
        );
      }
      return;
    }
    setState(() => _busyCampaignIds.add(email.id));
    NotificationService.clearCampaignAlertState(email.id);
    final idx = _history.indexWhere((e) => e.id == email.id);
    if (idx != -1 && mounted) {
      setState(() {
        _history[idx] = _history[idx].copyWith(status: 'Scheduled');
        _historyNotifier.value = List.of(_history);
      });
    }
    try {
      final res = await BackendService.resumeCampaign(email.id, forceWeekend: email.type == 'Single');
      await _loadHistory();
      if (mounted) {
        final immediate = res['startsImmediately'] == true;
        final timeLabel = (res['startTimeLabel'] ?? email.scheduledTime).toString();
        final dateLabel = (res['scheduledDate'] ?? email.scheduledDate).toString();
        AppTheme.showThemedSnackBar(
          context,
          immediate
              ? 'Resumed — starting now!'
              : 'Resumed — starts at $timeLabel on $dateLabel',
          icon: Icons.play_circle_filled_rounded,
          accentColor: AppTheme.successGreen,
        );
      }
    } catch (e) {
      if (mounted) {
        AppTheme.showThemedSnackBar(
          context,
          e.toString().replaceFirst('Exception: ', ''),
          accentColor: AppTheme.errorRed,
        );
      }
    } finally {
      if (mounted) setState(() => _busyCampaignIds.remove(email.id));
    }
  }

  void _showAllContacts() async {
    // Only backfill contacts that do not already have a saved entry, preserving their original schedule date.
    final existing = await StorageService.getContactsWithSources();
    final existingEmails = existing.map((c) => c.email.toLowerCase()).toSet();
    final Map<(String, String), List<String>> missingByTypeAndDate = {};
    for (final item in _history) {
      if (item.recipients.isEmpty) continue;
      final itemDate = (item.createdAt != null && item.createdAt!.trim().isNotEmpty)
          ? item.createdAt!.trim()
          : item.scheduledDate;
      for (final r in item.recipients) {
        final norm = r.trim().toLowerCase();
        if (norm.isNotEmpty && !existingEmails.contains(norm)) {
          existingEmails.add(norm);
          missingByTypeAndDate.putIfAbsent((item.type, itemDate), () => []).add(norm);
        }
      }
    }
    for (final entry in missingByTypeAndDate.entries) {
      await StorageService.saveContacts(entry.value, source: entry.key.$1, dateDmy: entry.key.$2);
    }
    final contacts = missingByTypeAndDate.isEmpty
        ? existing
        : await StorageService.getContactsWithSources();
    if (!mounted) return;
    showBlurredDialog(
      context: context,
      builder: (context) => _ContactsDialog(initialContacts: contacts),
    );
  }

  void _showEmailDetails(ScheduledEmail email) {
    _openDetailsCampaignId = email.id;
    showBlurredDialog(
      context: context,
      builder: (context) => _DetailsDialog(
        email: email,
        primaryColor: AppTheme.primaryBlue,
        historyNotifier: _historyNotifier,
        nowNotifier: _nowNotifier,
      ),
    ).then((_) {
      if (_openDetailsCampaignId == email.id) {
        _openDetailsCampaignId = null;
      }
    });
  }

  void _applyDashboardFilter(VoidCallback mutate, {bool autoSelectTab = false}) {
    _filterSpinnerTimer?.cancel();
    setState(() {
      mutate();
      _isFiltering = true;
      if (autoSelectTab) {
        final hasFilter = _typeFilter != 'All' || _dateFilter != 'All Dates' || _timeFilter != 'Any Time';
        if (hasFilter) {
          final hasOngoing = _history.any((e) => e.status != 'Success' && !e.status.startsWith('Failed') && _matchesDashboardFilters(e));
          final hasCompleted = _history.any((e) => (e.status == 'Success' || e.status.startsWith('Failed')) && _matchesDashboardFilters(e));
          final hasDrafts = _drafts.any(_matchesDashboardFilters);
          if (hasOngoing) {
            _tabSlideDir = 0 >= _selectedTab ? 1 : -1;
            _selectedTab = 0;
          } else if (hasCompleted) {
            _tabSlideDir = 1 >= _selectedTab ? 1 : -1;
            _selectedTab = 1;
          } else if (hasDrafts) {
            _tabSlideDir = 2 >= _selectedTab ? 1 : -1;
            _selectedTab = 2;
          }
        }
      }
    });
    _filterSpinnerTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _isFiltering = false);
    });
  }

  Future<void> _openDashboardFilterPopup() async {
    String draftType = _typeFilter;
    String draftDate = _dateFilter;
    String draftTime = _timeFilter;
    final highlighted = _history
        .map((e) => e.scheduledDate.trim().replaceAll('-', '/'))
        .where((d) => d.isNotEmpty)
        .toSet();

    await showBlurredDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final accent = AppTheme.isDark(ctx) ? AppTheme.lightBlue : AppTheme.primaryBlue;
          final hasLocal = draftType != 'All' || draftDate != 'All Dates' || draftTime != 'Any Time';
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(ctx),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.border(ctx)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: AppTheme.isDark(ctx) ? 0.38 : 0.14),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(Icons.tune_rounded, color: accent, size: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Filter Schedules',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary(ctx),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx), size: 20),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Schedule Type',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary(ctx),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in const [
                        ('All', 'All'),
                        ('Single', 'Single'),
                        ('Multiple', 'Multiple'),
                        ('PDF', 'File'),
                        ('Resend', 'Resend'),
                        ('MultiDay', 'Multi-Day'),
                      ])
                        GestureDetector(
                          onTap: () => setModalState(() => draftType = opt.$1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                            decoration: BoxDecoration(
                              color: draftType == opt.$1
                                  ? accent
                                  : AppTheme.surfaceBg(ctx),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: draftType == opt.$1 ? accent : AppTheme.border(ctx),
                              ),
                            ),
                            child: Text(
                              opt.$2,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: draftType == opt.$1 ? Colors.white : AppTheme.textPrimary(ctx),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Date & Time',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSecondary(ctx),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            final initial = draftDate == 'All Dates' ? null : DateHelpers.parseDmy(draftDate);
                            final res = await showModernCalendarDialog(
                              context: ctx,
                              initialDate: initial,
                              highlightedDmyDates: highlighted,
                              title: 'Filter by Date',
                              allowPastDates: true,
                            );
                            if (res == null) return;
                            setModalState(() {
                              draftDate = res.cleared
                                  ? 'All Dates'
                                  : (res.date != null ? res.formattedDmy : draftDate);
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceBg(ctx),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: draftDate != 'All Dates' ? accent : AppTheme.border(ctx),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.calendar_month_rounded, size: 17, color: draftDate != 'All Dates' ? accent : AppTheme.textSecondary(ctx)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    draftDate == 'All Dates' ? 'Any Date' : draftDate,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: draftDate != 'All Dates' ? accent : AppTheme.textPrimary(ctx),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceBg(ctx),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: draftTime != 'Any Time' ? accent : AppTheme.border(ctx),
                            ),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: draftTime,
                              isExpanded: true,
                              dropdownColor: AppTheme.cardBg(ctx),
                              borderRadius: BorderRadius.circular(14),
                              icon: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: draftTime != 'Any Time' ? accent : AppTheme.textSecondary(ctx)),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: draftTime != 'Any Time' ? accent : AppTheme.textPrimary(ctx),
                              ),
                              items: const [
                                DropdownMenuItem(value: 'Any Time', child: Text('Any Time')),
                                DropdownMenuItem(value: 'Morning', child: Text('Morning')),
                                DropdownMenuItem(value: 'Afternoon', child: Text('Afternoon')),
                                DropdownMenuItem(value: 'Evening', child: Text('Evening')),
                                DropdownMenuItem(value: 'Night', child: Text('Night')),
                              ],
                              onChanged: (val) {
                                if (val != null) setModalState(() => draftTime = val);
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      if (hasLocal)
                        TextButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _applyDashboardFilter(() {
                              _typeFilter = 'All';
                              _dateFilter = 'All Dates';
                              _timeFilter = 'Any Time';
                            });
                          },
                          icon: const Icon(Icons.close_rounded, size: 16, color: AppTheme.errorRed),
                          label: const Text(
                            'Clear',
                            style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, color: AppTheme.errorRed),
                          ),
                        ),
                      const Spacer(),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _applyDashboardFilter(() {
                            _typeFilter = draftType;
                            _dateFilter = draftDate;
                            _timeFilter = draftTime;
                          }, autoSelectTab: true);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.check_rounded, size: 17),
                        label: const Text(
                          'Apply Filter',
                          style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  bool _matchesDashboardFilters(ScheduledEmail e) {
    if (_typeFilter == 'Single' && e.type != 'Single') return false;
    if (_typeFilter == 'Multiple' && e.type != 'Multiple') return false;
    if (_typeFilter == 'PDF' && e.type != 'PDF') return false;
    if (_typeFilter == 'Resend' &&
        e.resentAt == null &&
        !(e.scheduleName?.toLowerCase().contains('resend') ?? false) &&
        !e.status.toLowerCase().contains('resend')) {
      return false;
    }
    if (_typeFilter == 'MultiDay' && !(e.dailyLimit > 0 && e.recipients.length > e.dailyLimit)) {
      return false;
    }
    if (_dateFilter != 'All Dates') {
      final norm = e.scheduledDate.trim().replaceAll('-', '/');
      if (norm != _dateFilter) return false;
    }
    if (_timeFilter != 'Any Time') {
      final dt = BackendService.parseScheduleDateTime(e.scheduledDate, e.scheduledTime);
      if (dt == null) return false;
      final h = dt.hour;
      if (_timeFilter == 'Morning' && (h < 5 || h >= 12)) return false;
      if (_timeFilter == 'Afternoon' && (h < 12 || h >= 17)) return false;
      if (_timeFilter == 'Evening' && (h < 17 || h >= 21)) return false;
      if (_timeFilter == 'Night' && (h >= 5 && h < 21)) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // Compute summary metrics & active list in a single O(N) pass.
    int scheduledCount = 0;
    int sentCount = 0;
    final ongoingList = <ScheduledEmail>[];
    final completedList = <ScheduledEmail>[];
    for (final e in _history) {
      if (e.status == 'Success') {
        sentCount++;
        completedList.add(e);
      } else if (e.status.startsWith('Failed')) {
        completedList.add(e);
      } else {
        scheduledCount++;
        ongoingList.add(e);
      }
    }
    final hasActiveFilter = _typeFilter != 'All' || _dateFilter != 'All Dates' || _timeFilter != 'Any Time';
    final filteredOngoing = hasActiveFilter
        ? ongoingList.where(_matchesDashboardFilters).toList()
        : ongoingList;
    final filteredCompleted = hasActiveFilter
        ? completedList.where(_matchesDashboardFilters).toList()
        : completedList;
    final filteredDrafts = hasActiveFilter
        ? _drafts.where(_matchesDashboardFilters).toList()
        : _drafts;
    final displayedList = _selectedTab == 0
        ? filteredOngoing
        : (_selectedTab == 1 ? filteredCompleted : filteredDrafts);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      body: ResponsiveCenter(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (details) {
            final vx = details.primaryVelocity ?? 0;
            if (vx < -250 && _selectedTab < 2) {
              setState(() {
                _tabSlideDir = 1;
                _selectedTab++;
              });
            } else if (vx > 250 && _selectedTab > 0) {
              setState(() {
                _tabSlideDir = -1;
                _selectedTab--;
              });
            }
          },
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
            // ── Sticky App Bar (Home Page Only) ────────────────────────────
            SliverAppBar(
              pinned: true,
              backgroundColor: Colors.transparent,
            flexibleSpace: buildGlassAppBarBackground(),
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            systemOverlayStyle: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: AppTheme.isDark(context) ? Brightness.light : Brightness.dark,
              statusBarBrightness: AppTheme.isDark(context) ? Brightness.dark : Brightness.light,
            ),
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppLogo(size: 24, padding: 4, borderRadius: 10),
                const SizedBox(width: 8),
                Text(
                  'MailFlow',
                  style: TextStyle(
                    fontFamily: 'Outfit', fontSize: 19, fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.24)),
                  ),
                  child: Text(
                    'v$_currentVersion',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              Stack(
                alignment: Alignment.topRight,
                children: [
                  IconButton(
                    tooltip: 'Check for Updates',
                    onPressed: () => _showUpdatePopup(),
                    icon: ValueListenableBuilder<UpdateDownloadSnapshot>(
                      valueListenable: UpdateService.downloadNotifier,
                      builder: (context, dl, _) {
                        final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
                        final isDownloading = dl.status == UpdateDownloadStatus.downloading;
                        return AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: isDownloading
                              ? SizedBox(
                                  key: const ValueKey('upd_downloading'),
                                  width: 24,
                                  height: 24,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      CircularProgressIndicator(
                                        value: dl.progress > 0 ? dl.progress : null,
                                        strokeWidth: 2,
                                        color: accent,
                                        backgroundColor: accent.withValues(alpha: 0.18),
                                      ),
                                      ClipRect(
                                        child: Icon(Icons.arrow_downward_rounded, color: accent, size: 14)
                                            .animate(onPlay: (c) => c.repeat())
                                            .fadeIn(duration: 160.ms, curve: Curves.easeOut)
                                            .moveY(begin: -8, end: 8, duration: 760.ms, curve: Curves.easeInOut)
                                            .fadeOut(delay: 580.ms, duration: 180.ms),
                                      ),
                                    ],
                                  ),
                                )
                              : _isCheckingUpdate
                                  ? ClipRect(
                                      key: const ValueKey('upd_checking'),
                                      child: Icon(Icons.arrow_downward_rounded, color: accent, size: 22)
                                          .animate(onPlay: (c) => c.repeat())
                                          .moveY(begin: -6, end: 6, duration: 680.ms, curve: Curves.easeInOut),
                                    )
                                  : _showUpdateCheckTick
                                      ? const Icon(
                                          Icons.check_circle_rounded,
                                          key: ValueKey('upd_tick'),
                                          color: AppTheme.successGreen,
                                          size: 22,
                                        )
                                      : _hasUpdate
                                          ? ClipRect(
                                              key: const ValueKey('upd_avail'),
                                              child: Icon(Icons.arrow_downward_rounded, color: accent, size: 22)
                                                  .animate(onPlay: (c) => c.repeat())
                                                  .fadeIn(duration: 160.ms, curve: Curves.easeOut)
                                                  .moveY(begin: -8, end: 8, duration: 760.ms, curve: Curves.easeInOut)
                                                  .fadeOut(delay: 580.ms, duration: 180.ms),
                                            )
                                          : Icon(
                                              Icons.system_update_alt_rounded,
                                              key: const ValueKey('upd_idle'),
                                              color: accent,
                                              size: 22,
                                            ),
                        );
                      },
                    ),
                  ),
                  if (_hasUpdate)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: const BoxDecoration(
                          color: AppTheme.errorRed,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              IconButton(
                icon: Icon(Icons.data_usage_rounded, color: AppTheme.textSecondary(context), size: 22),
                tooltip: 'Email Limits',
                onPressed: () => Navigator.push(context, BlurredPageRoute(builder: (_) => const EmailLimitScreen())),
              ),
              PopupMenuButton<String>(
                icon: ValueListenableBuilder<CloudStatus>(
                  valueListenable: BackendService.cloudStatus,
                  builder: (context, status, _) {
                    final dotColor = status == CloudStatus.connected
                        ? AppTheme.successGreen
                        : (status == CloudStatus.connecting || status == CloudStatus.slow
                            ? AppTheme.warningAmber
                            : AppTheme.errorRed);
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(Icons.more_vert_rounded, color: AppTheme.textSecondary(context), size: 22),
                        Positioned(
                          right: -1,
                          top: -1,
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppTheme.cardBg(context), width: 1),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                tooltip: 'More',
                position: PopupMenuPosition.under,
                offset: const Offset(0, 8),
                popUpAnimationStyle: const AnimationStyle(
                  duration: Duration(milliseconds: 250),
                  reverseDuration: Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                ),
                color: AppTheme.cardBg(context),
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: AppTheme.border(context)),
                ),
                onSelected: (val) async {
                  if (val == 'cloud') {
                    final ok = await BackendService.verifyCloudConnection();
                    if (ok) await _loadHistory();
                    if (!mounted) return;
                    final st = BackendService.cloudStatus.value;
                    AppTheme.showThemedSnackBar(
                      context,
                      st == CloudStatus.connected
                          ? 'Cloud connected (Realtime active)'
                          : (st == CloudStatus.slow
                              ? 'Net speed is slow — Cloud connected with high latency'
                              : 'No internet connection — connect to sync'),
                      icon: st == CloudStatus.connected
                          ? Icons.cloud_done_rounded
                          : (st == CloudStatus.slow ? Icons.network_check_rounded : Icons.cloud_off_rounded),
                      accentColor: st == CloudStatus.connected
                          ? AppTheme.successGreen
                          : (st == CloudStatus.slow ? AppTheme.warningAmber : AppTheme.errorRed),
                    );
                  }
                  if (val == 'contacts') _showAllContacts();
                  if (val == 'templates') Navigator.push(context, BlurredPageRoute(builder: (_) => const SettingsScreen()));
                  if (val == 'app_settings') Navigator.push(context, BlurredPageRoute(builder: (_) => const AppSettingsScreen()));
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'cloud',
                    child: ValueListenableBuilder<CloudStatus>(
                      valueListenable: BackendService.cloudStatus,
                      builder: (context, status, _) {
                        final isConnected = status == CloudStatus.connected;
                        final isSlow = status == CloudStatus.slow;
                        final isConnecting = status == CloudStatus.connecting;
                        final clr = isConnected
                            ? AppTheme.successGreen
                            : ((isConnecting || isSlow) ? AppTheme.warningAmber : AppTheme.errorRed);
                        final text = isConnected
                            ? 'Cloud Connected'
                            : (isSlow
                                ? 'Net Speed Slow (${BackendService.lastLatencyMs}ms)'
                                : (isConnecting ? 'Connecting...' : 'Cloud Offline (Tap)'));
                        return Row(
                          children: [
                            Icon(
                              isConnected
                                  ? Icons.cloud_done_rounded
                                  : (isSlow
                                      ? Icons.network_check_rounded
                                      : (isConnecting ? Icons.cloud_sync_rounded : Icons.cloud_off_rounded)),
                              color: clr,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                text,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: clr,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  PopupMenuItem(
                    value: 'contacts',
                    child: Row(
                      children: [
                        Icon(Icons.contacts_outlined,
                            color: AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue, size: 18),
                        const SizedBox(width: 10),
                        Text('Saved Contacts',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.textPrimary(context))),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'templates',
                    child: Row(
                      children: [
                        Icon(Icons.article_outlined, color: AppTheme.textSecondary(context), size: 18),
                        const SizedBox(width: 10),
                        Text('Templates',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.textPrimary(context))),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'app_settings',
                    child: Row(
                      children: [
                        Icon(Icons.settings_outlined, color: AppTheme.textSecondary(context), size: 18),
                        const SizedBox(width: 10),
                        Text('Settings',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.textPrimary(context))),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(height: 1, color: AppTheme.border(context)),
            ),
          ),

          // ── Update Notification Banner (Zero overlap, dismissible) ────────
          if (_hasUpdate && !_bannerDismissed)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceBg(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.30)),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primaryBlue.withOpacity(0.08),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.campaign_rounded, color: AppTheme.primaryBlue, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _showUpdatePopup(),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Update Available: v${_latestVersion ?? "New"}',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary(context),
                                ),
                              ),
                              const Text(
                                'Tap to download and install new features',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  color: AppTheme.textMid,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () => _showUpdatePopup(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryBlue,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Update', style: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => setState(() => _bannerDismissed = true),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(Icons.close_rounded, size: 16, color: AppTheme.textLight),
                        ),
                      ),
                    ],
                  ),
                ).animate().fade(duration: 400.ms).slideY(begin: -0.2, end: 0.0),
              ),
            ),

          // ── In-App Event Alert Banner (Start / Done / Failed) ─────
          if (_latestAlert != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: _RealtimeEventBanner(
                  event: _latestAlert!,
                  onTap: () => _showEmailDetails(_latestAlert!.email),
                  onDismiss: () => setState(() => _latestAlert = null),
                ),
              ),
            ),

          // ── Header hero card (always visible) ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: GestureDetector(
                onTap: () => _openScheduleModal(),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppTheme.primaryBlue, AppTheme.accentBlue],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primaryBlue.withOpacity(0.28),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(Icons.send_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 16),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Schedule New Email',
                              style: TextStyle(
                                color: Colors.white, fontFamily: 'Outfit',
                                fontSize: 18, fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Tap to set up sender, recipients,\nsubject, body & time',
                              style: TextStyle(
                                color: Colors.white70, fontFamily: 'Inter', fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.18),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 20),
                      ),
                    ],
                  ),
                ).animate().fade(duration: 500.ms).slideY(begin: 0.3, end: 0.0),
              ),
            ),
          ),

          // â”€â”€ Stats row â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                children: [
                  _StatChip(
                    icon: Icons.schedule_rounded,
                    label: 'Scheduled',
                    value: '$scheduledCount',
                    color: AppTheme.primaryBlue,
                    onTap: () => setState(() => _selectedTab = 0),
                  ),
                  const SizedBox(width: 12),
                  _StatChip(
                    icon: Icons.check_circle_rounded,
                    label: 'Sent',
                    value: '$sentCount',
                    color: AppTheme.successGreen,
                    onTap: () => setState(() => _selectedTab = 1),
                  ),
                  const SizedBox(width: 12),
                  _StatChip(
                    icon: Icons.speed_rounded,
                    label: 'Total Per Day',
                    value: '$_totalDailySent',
                    color: _totalDailySent >= 150 ? AppTheme.errorRed : (_totalDailySent >= 100 ? AppTheme.warningAmber : AppTheme.textMid),
                    onTap: () => Navigator.push(context, BlurredPageRoute(builder: (_) => const EmailLimitScreen())),
                  ),
                ],
              ).animate(delay: 200.ms).fade(duration: 400.ms),
            ),
          ),

          // Animated Category Tabs (Ongoing / Completed / Drafts) + Filter Popup Trigger
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: SizedBox(
                height: 46,
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceBg(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.border(context)),
                        ),
                        child: Row(
                          children: [
                            _buildTabChip(0, 'Ongoing', filteredOngoing.length),
                            _buildTabChip(1, 'Completed', filteredCompleted.length),
                            _buildTabChip(2, 'Drafts', filteredDrafts.length),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 46,
                      child: Container(
                        decoration: BoxDecoration(
                          color: hasActiveFilter
                              ? AppTheme.primaryBlue.withValues(alpha: 0.14)
                              : AppTheme.surfaceBg(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: hasActiveFilter ? AppTheme.primaryBlue : AppTheme.border(context),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(13),
                              onTap: _openDashboardFilterPopup,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Icon(
                                      Icons.tune_rounded,
                                      size: 20,
                                      color: hasActiveFilter ? AppTheme.primaryBlue : AppTheme.textSecondary(context),
                                    ),
                                    if (hasActiveFilter)
                                      Positioned(
                                        right: -2,
                                        top: -2,
                                        child: Container(
                                          width: 7,
                                          height: 7,
                                          decoration: const BoxDecoration(
                                            color: AppTheme.primaryBlue,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (hasActiveFilter)
                              InkWell(
                                borderRadius: BorderRadius.circular(13),
                                onTap: () => _applyDashboardFilter(() {
                                  _typeFilter = 'All';
                                  _dateFilter = 'All Dates';
                                  _timeFilter = 'Any Time';
                                }),
                                child: const Padding(
                                  padding: EdgeInsets.only(right: 9, top: 10, bottom: 10),
                                  child: Icon(Icons.close_rounded, size: 17, color: AppTheme.errorRed),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Email list (supports horizontal swipe between Ongoing / Completed / Drafts)
          SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.topCenter,
                children: [
                  ...previousChildren,
                  if (currentChild != null) currentChild,
                ],
              ),
              transitionBuilder: (child, anim) {
                final beginOffset = Offset(_tabSlideDir * 0.07, 0);
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: beginOffset, end: Offset.zero).animate(anim),
                    child: child,
                  ),
                );
              },
              child: ConstrainedBox(
                key: ValueKey<int>(_selectedTab),
                constraints: const BoxConstraints(minHeight: 340),
                child: _isLoading && _selectedTab != 2
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 80),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : (_isFiltering
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 64),
                            child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
                          )
                        : displayedList.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(vertical: 40),
                                child: hasActiveFilter
                                    ? Center(
                                        child: Text(
                                          'No schedules match the selected filters.',
                                          style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textSecondary(context)),
                                        ),
                                      )
                                    : (_selectedTab == 2
                                        ? Center(
                                            child: Text(
                                              'No saved drafts yet',
                                              style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textSecondary(context)),
                                            ),
                                          )
                                        : _EmptyState(onTap: () => _openScheduleModal())),
                              )
                            : Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                            child: ListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              padding: EdgeInsets.zero,
                              itemCount: displayedList.length,
                              itemBuilder: (context, index) {
                                final item = displayedList[index];
                                final isDraftTab = _selectedTab == 2;
                                return _EmailCard(
                                  item: item,
                                  index: index,
                                  isBusy: _busyCampaignIds.contains(item.id),
                                  nowNotifier: isDraftTab ? null : _nowNotifier,
                                  onTap: () => isDraftTab
                                      ? _openScheduleModal(existingEmail: item, isDraft: true)
                                      : _showEmailDetails(item),
                                  onEdit: () => _openScheduleModal(existingEmail: item, isDraft: isDraftTab),
                                  onResend: () => _openResendModal(item),
                                  onDelete: () => isDraftTab ? _deleteDraft(item) : _deleteEmail(item),
                                  onStop: () => _stopEmail(item),
                                  onResume: () => _resumeEmail(item),
                                );
                              },
                            ),
                          )),
              ),
            ),
          ),
        ],
      ),
    ),
    ),
    );
  }

  Widget _buildTabChip(int index, String label, int count) {
    final selected = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          if (_selectedTab == index) return;
          setState(() {
            _tabSlideDir = index > _selectedTab ? 1 : -1;
            _selectedTab = index;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryBlue : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$label (',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? Colors.white : AppTheme.textSecondary(context),
                  ),
                ),
                SizedBox(
                  width: 14,
                  height: 14,
                  child: Center(
                    child: _isFiltering
                        ? SizedBox(
                            width: 10,
                            height: 10,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: selected ? Colors.white : AppTheme.primaryBlue,
                            ),
                          )
                        : Text(
                            '$count',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11.5,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                              color: selected ? Colors.white : AppTheme.textSecondary(context),
                            ),
                          ),
                  ),
                ),
                Text(
                  ')',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? Colors.white : AppTheme.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
//  HELPER WIDGETS
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
class _RealtimeEventBanner extends StatelessWidget {
  final CampaignNotificationEvent event;
  final VoidCallback onTap;
  final VoidCallback onDismiss;
  const _RealtimeEventBanner({
    required this.event,
    required this.onTap,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDone = event.kind == CampaignEventKind.completed;
    final bool isFailed = event.kind == CampaignEventKind.failed;
    final Color color = isDone
        ? AppTheme.successGreen
        : (isFailed ? AppTheme.errorRed : AppTheme.primaryBlue);
    final IconData icon = isDone
        ? Icons.check_circle_rounded
        : (isFailed ? Icons.error_rounded : Icons.notifications_active_rounded);
    final String title = isDone
        ? 'Done: ${event.displayName}'
        : (isFailed ? 'Failed: ${event.displayName}' : 'Sending Started: ${event.displayName}');
    final String subtitle = isDone
        ? 'All ${event.email.sentCount}/${event.email.recipients.length} emails sent'
        : (isFailed
            ? event.email.status
            : '${event.email.recipients.length} recipient${event.email.recipients.length == 1 ? '' : 's'}'
                '${event.activeParallelCount > 1 ? ' • ${event.activeParallelCount} running in parallel' : ''}');

    return GlassContainer(
      borderRadius: 16,
      blurSigma: 14,
      color: color.withValues(alpha: 0.10),
      borderColor: color.withValues(alpha: 0.35),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          color: AppTheme.textMid,
                        ),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  onTap: onDismiss,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 16, color: AppTheme.textLight),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).animate().fade(duration: 280.ms).blur(begin: const Offset(8, 8), end: Offset.zero, duration: 280.ms).slideY(begin: -0.15, end: 0);
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Color color;
  final VoidCallback? onTap;
  const _StatChip({required this.icon, required this.label, required this.value, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
          decoration: BoxDecoration(
            color: color.withOpacity(0.07),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withOpacity(0.15)),
          ),
          child: Row(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 6),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(value, style: TextStyle(color: color, fontFamily: 'Outfit', fontSize: 17, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(label, style: const TextStyle(color: AppTheme.textLight, fontFamily: 'Inter', fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onTap;
  const _EmptyState({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withOpacity(0.08),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.mail_outline_rounded, size: 36, color: AppTheme.primaryBlue),
            ).animate().fade().scale(),
            const SizedBox(height: 20),
            const Text(
              'No emails scheduled yet',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 18, fontWeight: FontWeight.w600, color: AppTheme.textDark),
            ).animate(delay: 100.ms).fade(),
            const SizedBox(height: 8),
            const Text(
              'Tap the card above to schedule\nyour first automated email',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textLight),
            ).animate(delay: 200.ms).fade(),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Schedule Email'),
            ).animate(delay: 300.ms).fade().scale(),
          ],
        ),
      ),
    );

  }
}

class _EmailCard extends StatelessWidget {
  final ScheduledEmail item;
  final int index;
  final bool isBusy;
  final ValueNotifier<DateTime>? nowNotifier;
  final VoidCallback onTap, onEdit, onResend, onDelete, onStop, onResume;
  const _EmailCard({
    required this.item,
    required this.index,
    this.isBusy = false,
    this.nowNotifier,
    required this.onTap,
    required this.onEdit,
    required this.onResend,
    required this.onDelete,
    required this.onStop,
    required this.onResume,
  });

  Color _statusColor() {
    if (item.status == 'Success') return AppTheme.successGreen;
    if (item.status.startsWith('Failed')) return AppTheme.errorRed;
    if (item.status == 'Paused') return Colors.grey;
    if (item.status.startsWith('Doing') || item.status.startsWith('Sending') || item.status.startsWith('Day') || item.status.startsWith('Merge Day') || item.status == 'Running') return AppTheme.primaryBlue;
    return AppTheme.warningAmber;
  }

  String _statusLabel() {
    if (item.status.startsWith('Day ')) return item.status;
    if (item.status.startsWith('Doing it...')) return item.status;
    return item.status;
  }

  bool get _isActive => item.status.startsWith('Doing') || item.status.startsWith('Sending') || item.status.startsWith('Day ') || item.status.startsWith('Merge Day') || item.status == 'Running';
  bool get _isPaused => item.status == 'Paused';
  bool get _isSuccess => item.status == 'Success';
  bool get _isFailed => item.status.startsWith('Failed');
  bool get _isPdfCampaign => item.type == 'PDF' && item.dailyLimit > 0;
  bool get _isPausable => !_isSuccess && !_isFailed;

  Widget _buildStatusIconBox(BuildContext context, Color clr) {
    final isDark = AppTheme.isDark(context);
    final String assetPath = _isActive
        ? 'assets/icons/email_ongoing.gif'
        : (_isSuccess ? 'assets/icons/email_completed.gif' : 'assets/icons/email_pending.gif');
    return Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.92) : clr.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isDark ? clr.withValues(alpha: 0.45) : clr.withValues(alpha: 0.22),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Image.asset(
          assetPath,
          fit: BoxFit.contain,
          gaplessPlayback: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final clr = _statusColor();
    final total = item.recipients.length;
    final sent = item.sentCount;
    final progress = total > 0 ? sent / total : 0.0;

    final canResend = _isSuccess || _isFailed || item.status.startsWith('Daily limit') || item.status.startsWith('Limit Reached');
    final canEdit = !_isSuccess && !_isFailed && !_isActive;
    final hasDaysPlan = (item.type == 'PDF' || item.isMerged) && item.dailyLimit > 0 && item.recipients.length > item.dailyLimit;
    final canPause = _isPausable && (_isActive || item.status == 'Scheduled');
    final canResume = _isPausable && _isPaused;

    final actionButtons = <Widget>[
      if (item.status != 'Draft')
        _ActionBtn(icon: Icons.info_outline_rounded, label: 'Info', color: AppTheme.textSecondary(context), onTap: onTap),
      if (canResend)
        _ActionBtn(icon: Icons.replay_circle_filled_rounded, label: 'Resend', color: AppTheme.primaryBlue, onTap: onResend),
      if (canEdit)
        _ActionBtn(icon: Icons.edit_rounded, label: 'Edit', color: AppTheme.primaryBlue, onTap: onEdit),
      if (hasDaysPlan)
        _ActionBtn(icon: Icons.calendar_view_day_rounded, label: 'Plan', color: AppTheme.accentBlue, onTap: () => showMultiDayPlanDialog(context, email: item)),
      if (canPause)
        _ActionBtn(icon: Icons.pause_circle_rounded, label: 'Pause', color: AppTheme.warningAmber, isLoading: isBusy, onTap: isBusy ? () {} : onStop),
      if (canResume)
        _ActionBtn(icon: Icons.play_circle_rounded, label: 'Resume', color: AppTheme.successGreen, isLoading: isBusy, onTap: isBusy ? () {} : onResume),
      if (_isActive)
        _ActionBtn(
          icon: Icons.lock_outline_rounded,
          label: 'Delete',
          color: AppTheme.textLight,
          onTap: () => AppTheme.showThemedSnackBar(
            context,
            'Pause this ongoing schedule first before deleting it.',
            accentColor: AppTheme.warningAmber,
          ),
        )
      else
        _ActionBtn(icon: Icons.delete_rounded, label: 'Delete', color: AppTheme.errorRed, onTap: onDelete),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.border(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildStatusIconBox(context, clr),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  (item.scheduleName != null && item.scheduleName!.isNotEmpty)
                                      ? item.scheduleName!
                                      : (item.subject.isNotEmpty ? item.subject : '(No Subject)'),
                                  style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 15, color: AppTheme.textPrimary(context)),
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                constraints: const BoxConstraints(maxWidth: 128),
                                decoration: BoxDecoration(
                                  color: clr.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _statusLabel(),
                                  style: TextStyle(color: clr, fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 10),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.right,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: AppTheme.primaryBlue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
                              child: Text(
                                item.type == 'PDF' ? 'File' : item.type,
                                style: const TextStyle(fontFamily: 'Inter', fontSize: 10, color: AppTheme.primaryBlue, fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(child: Text(
                              '${item.recipients.length} recipient${item.recipients.length == 1 ? '' : 's'}',
                              style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textLight),
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                            )),
                          ]),
                          const SizedBox(height: 3),
                          Text(
                            item.status == 'Success' && item.completedAt != null
                                ? 'Start: ${item.scheduledTime}  •  End: ${DateHelpers.formatShortDateTime(item.completedAt!, referenceDate: DateHelpers.parseDmy(item.scheduledDate))}'
                                : item.scheduledTime,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textMid),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (total > 1) ...[
                  const SizedBox(height: 8),
                  Builder(
                    builder: (context) {
                      final gap = item.delayMinutes;
                      String fmtMin(int m) => m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '$m min';
                      final totalMin = gap <= 0 ? 1 : (total - 1) * gap;
                      final remainingCount = (total - sent).clamp(0, total);
                      final remainingMin = gap <= 0
                          ? (remainingCount > 0 ? 1 : 0)
                          : (remainingCount > 1 ? (remainingCount - 1) * gap : 0);
                      final isMultiDay = item.dailyLimit > 0 && total > item.dailyLimit;
                      final summaryText = gap <= 0
                          ? 'Instant burst • Total: ~1 min • Left: ${remainingCount > 0 ? '~1 min' : '0 min'}'
                          : '${gap}m gap • Total: ${fmtMin(totalMin)} • Left: ${fmtMin(remainingMin)}';
                      final accentColor = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;

                      if (!isMultiDay) {
                        return Text(
                          summaryText,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: accentColor,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        );
                      }

                      final days = BackendService.buildMultiDayPlan(item);
                      final isTerminal = item.status == 'Success' || item.status.startsWith('Failed');
                      int? ongoingDayNum;
                      if (!isTerminal) {
                        for (final d in days) {
                          final doneInDay = d.items.where((i) => i.status == 'sent' || i.status == 'failed').length;
                          if (doneInDay < d.items.length) {
                            ongoingDayNum = d.dayNumber;
                            break;
                          }
                        }
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            summaryText,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accentColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (days.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            _MultiDayChipsStrip(
                              days: days,
                              gap: gap,
                              ongoingDayNum: ongoingDayNum,
                              accentColor: accentColor,
                              fmtMin: fmtMin,
                              onTapDay: (dayNum) => showMultiDayPlanDialog(
                                context,
                                email: item,
                                initialExpandedDay: dayNum,
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
                // Live 60s pre-start countdown, sending delay ticker, or Done badge
                if (nowNotifier != null)
                  _CountdownBanner(item: item, nowNotifier: nowNotifier!),
                // Progress bar for active or multi-day PDF campaigns
                if (_isSuccess) ...[
                  if (total > 1) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, size: 14, color: AppTheme.successGreen),
                        const SizedBox(width: 5),
                        Text(
                          '$sent / $total completed',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.successGreen,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    item.completedAt != null
                        ? 'Start: ${item.scheduledDate} ${item.scheduledTime} • End: ${DateHelpers.formatDmy(item.completedAt!)} ${DateHelpers.formatTime(item.completedAt!)}'
                        : 'Start: ${item.scheduledDate} ${item.scheduledTime}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                ] else if ((_isPdfCampaign || _isActive) && !_isSuccess && total > 0) ...[
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _isActive
                              ? '$sent / $total sent • ${(total - sent).clamp(0, total)} left • #${(sent + 1).clamp(1, total)} ongoing'
                              : '$sent / $total sent • ${(total - sent).clamp(0, total)} left',
                          style: TextStyle(fontFamily: 'Inter', fontSize: 11, color: clr, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${(progress * 100).toStringAsFixed(1)}%', style: TextStyle(fontFamily: 'Inter', fontSize: 11, color: clr, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      backgroundColor: clr.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(clr),
                      minHeight: 5,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  height: 1,
                  color: AppTheme.border(context).withValues(alpha: 0.55),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (int i = 0; i < actionButtons.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: actionButtons[i]),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ).animate().fade(duration: 240.ms, delay: (index * 30).ms).slideX(begin: 0.03, end: 0),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final String? label;
  final Color color;
  final bool isLoading;
  final VoidCallback onTap;
  const _ActionBtn({required this.icon, this.label, required this.color, this.isLoading = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: label != null
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isLoading)
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2, color: color),
                      )
                    else
                      Icon(icon, color: color, size: 15),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : SizedBox(
                width: 38,
                height: 38,
                child: Icon(icon, color: color, size: 18),
              ),
      ),
    );
  }
}

class _ContactsDialog extends StatefulWidget {
  final List<SavedContact> initialContacts;
  const _ContactsDialog({required this.initialContacts});

  @override
  State<_ContactsDialog> createState() => _ContactsDialogState();
}

class _ContactsDialogState extends State<_ContactsDialog> {
  late List<SavedContact> _contacts;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _dateSearchCtrl = TextEditingController();
  String _selectedFilter = 'All'; // All | Single | Multiple | PDF
  String _selectedDateFilter = 'All Dates';
  String _sortMode = 'Recent'; // Recent | A-Z | Z-A

  @override
  void initState() {
    super.initState();
    _contacts = _dedupeContacts(widget.initialContacts);
    _searchCtrl.addListener(() => setState(() {}));
    _dateSearchCtrl.addListener(() => setState(() {}));
  }

  List<SavedContact> _dedupeContacts(List<SavedContact> raw) {
    final byEmail = <String, SavedContact>{};
    for (final c in raw) {
      final key = c.email.trim().toLowerCase();
      if (key.isEmpty) continue;
      final existing = byEmail[key];
      if (existing == null) {
        byEmail[key] = SavedContact(
          email: key,
          sources: Set<String>.from(c.sources),
          savedDate: c.savedDate,
          savedTime: c.savedTime,
        );
      } else {
        existing.sources.addAll(c.sources);
        final existingDt = existing.savedDate != null ? DateHelpers.parseDmy(existing.savedDate!) : null;
        final nextDt = c.savedDate != null ? DateHelpers.parseDmy(c.savedDate!) : null;
        if (nextDt != null && (existingDt == null || nextDt.isAfter(existingDt))) {
          byEmail[key] = SavedContact(
            email: key,
            sources: existing.sources,
            savedDate: c.savedDate,
            savedTime: c.savedTime ?? existing.savedTime,
          );
        }
      }
    }
    return byEmail.values.toList();
  }

  Widget _highlightedEmailText(
    BuildContext ctx,
    String email,
    String query,
    Color accent, {
    double fontSize = 13.5,
  }) {
    final baseStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: fontSize,
      fontWeight: FontWeight.w500,
      color: AppTheme.textPrimary(ctx),
    );
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return Text(email, style: baseStyle, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    final lower = email.toLowerCase();
    final spans = <TextSpan>[];
    int start = 0;
    while (true) {
      final idx = lower.indexOf(q, start);
      if (idx < 0) {
        if (start < email.length) spans.add(TextSpan(text: email.substring(start)));
        break;
      }
      if (idx > start) spans.add(TextSpan(text: email.substring(start, idx)));
      spans.add(
        TextSpan(
          text: email.substring(idx, idx + q.length),
          style: TextStyle(
            color: accent,
            fontWeight: FontWeight.w800,
            backgroundColor: accent.withValues(alpha: 0.16),
          ),
        ),
      );
      start = idx + q.length;
    }
    return Text.rich(TextSpan(style: baseStyle, children: spans), maxLines: 1, overflow: TextOverflow.ellipsis);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _dateSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openDateCalendar() async {
    final existing = DateHelpers.parseDmy(_dateSearchCtrl.text.trim());
    final res = await showModernCalendarDialog(
      context: context,
      initialDate: existing,
      highlightedDmyDates: _contacts.map((c) => c.savedDate).whereType<String>().toSet(),
      title: 'Filter Contacts by Date',
    );
    if (!mounted || res == null) return;
    if (res.cleared) {
      _dateSearchCtrl.clear();
    } else if (res.date != null) {
      _dateSearchCtrl.text = res.formattedDmy;
    }
  }

  Color _sourceColor(String src) {
    switch (src) {
      case 'PDF':
        return AppTheme.successGreen;
      case 'Multiple':
        return const Color(0xFF8B5CF6);
      default:
        return AppTheme.primaryBlue;
    }
  }

  List<String> get _availableDates {
    final keys = _contacts
        .map((c) => (c.savedDate != null && c.savedDate!.trim().isNotEmpty) ? c.savedDate!.trim() : 'Earlier')
        .toSet()
        .toList();
    keys.sort((a, b) {
      final da = a == 'Earlier' ? null : DateHelpers.parseDmy(a);
      final db = b == 'Earlier' ? null : DateHelpers.parseDmy(b);
      if (da == null && db == null) return a.compareTo(b);
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
    return ['All Dates', ...keys];
  }

  List<SavedContact> get _filteredContacts {
    final query = _searchCtrl.text.trim().toLowerCase();
    final dateQuery = _dateSearchCtrl.text.trim().replaceAll('-', '/');
    final filtered = _contacts.where((c) {
      if (_selectedFilter != 'All' && !c.sources.contains(_selectedFilter)) {
        return false;
      }
      if (_selectedDateFilter != 'All Dates') {
        final cDate = (c.savedDate != null && c.savedDate!.trim().isNotEmpty) ? c.savedDate!.trim() : 'Earlier';
        if (cDate != _selectedDateFilter) return false;
      }
      if (dateQuery.isNotEmpty) {
        final cDate = (c.savedDate ?? '').replaceAll('-', '/');
        if (!cDate.contains(dateQuery)) return false;
      }
      if (query.isNotEmpty && !c.email.contains(query)) {
        return false;
      }
      return true;
    }).toList();
    if (_sortMode == 'A-Z') {
      filtered.sort((a, b) => a.email.compareTo(b.email));
    } else if (_sortMode == 'Z-A') {
      filtered.sort((a, b) => b.email.compareTo(a.email));
    } else {
      // Recent: newest savedDate first, then reverse insertion order
      final rev = filtered.reversed.toList();
      rev.sort((a, b) {
        final da = a.savedDate != null ? DateHelpers.parseDmy(a.savedDate!) : null;
        final db = b.savedDate != null ? DateHelpers.parseDmy(b.savedDate!) : null;
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return db.compareTo(da);
      });
      return rev;
    }
    return filtered;
  }

  int _countFor(String filter) {
    if (filter == 'All') return _contacts.length;
    return _contacts.where((c) => c.sources.contains(filter)).length;
  }

  Map<String, List<SavedContact>> _groupByDate(List<SavedContact> items) {
    final groups = <String, List<SavedContact>>{};
    for (final c in items) {
      final key = (c.savedDate != null && c.savedDate!.trim().isNotEmpty) ? c.savedDate!.trim() : 'Earlier';
      groups.putIfAbsent(key, () => []).add(c);
    }
    final sortedKeys = groups.keys.toList()
      ..sort((a, b) {
        final da = a == 'Earlier' ? null : DateHelpers.parseDmy(a);
        final db = b == 'Earlier' ? null : DateHelpers.parseDmy(b);
        if (da == null && db == null) return a.compareTo(b);
        if (da == null) return 1;
        if (db == null) return -1;
        return db.compareTo(da);
      });
    return {for (final k in sortedKeys) k: groups[k]!};
  }

  Future<void> _openDateContactsPopup(String dateKey, List<SavedContact> initialGroup) async {
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
    final day = dateKey == 'Earlier' ? '' : DateHelpers.weekdayName(dateKey);
    final dateTitle = day.isNotEmpty ? '$dateKey ($day)' : dateKey;
    final group = List<SavedContact>.of(initialGroup);
    String? copiedEmail;
    Timer? copiedTimer;

    await showBlurredDialog<void>(
      context: context,
      builder: (popupCtx) => StatefulBuilder(
        builder: (ctx, setPopupState) {
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
            backgroundColor: AppTheme.cardBg(ctx),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 640,
                maxHeight: MediaQuery.of(ctx).size.height * 0.72,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.calendar_today_rounded, size: 17, color: accent),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                dateTitle,
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary(ctx),
                                ),
                              ),
                              Text(
                                '${group.length} ${group.length == 1 ? 'contact' : 'contacts'}',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  color: AppTheme.textSecondary(ctx),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                          onPressed: () => Navigator.pop(popupCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(color: AppTheme.border(ctx), height: 1),
                    const SizedBox(height: 6),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        itemCount: group.length,
                        separatorBuilder: (_, __) => Divider(color: AppTheme.border(ctx), height: 1),
                        itemBuilder: (_, i) {
                          final contact = group[i];
                          final sources = contact.sources.toList()..sort();
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                CircleAvatar(
                                  radius: 17,
                                  backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                  child: Text(
                                    contact.email[0].toUpperCase(),
                                    style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(
                                        contact.email,
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                          color: AppTheme.textPrimary(ctx),
                                        ),
                                      ),
                                      if (sources.isNotEmpty || contact.savedTime != null) ...[
                                        const SizedBox(height: 5),
                                        Wrap(
                                          spacing: 5,
                                          runSpacing: 4,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            if (contact.savedTime != null)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: AppTheme.surfaceBg(ctx),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: AppTheme.border(ctx)),
                                                ),
                                                child: Text(
                                                  contact.savedTime!,
                                                  style: TextStyle(
                                                    fontFamily: 'Inter',
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: AppTheme.textSecondary(ctx),
                                                  ),
                                                ),
                                              ),
                                            ...sources.map((s) {
                                              final c = _sourceColor(s);
                                              return Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: c.withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  s,
                                                  style: TextStyle(fontFamily: 'Inter', fontSize: 10.5, fontWeight: FontWeight.w700, color: c),
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Copy email',
                                  icon: Icon(
                                    copiedEmail == contact.email ? Icons.check_rounded : Icons.copy_rounded,
                                    size: 17,
                                    color: copiedEmail == contact.email
                                        ? AppTheme.successGreen
                                        : AppTheme.textSecondary(ctx),
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: contact.email));
                                    copiedTimer?.cancel();
                                    setPopupState(() => copiedEmail = contact.email);
                                    copiedTimer = Timer(const Duration(seconds: 2), () {
                                      if (popupCtx.mounted) {
                                        setPopupState(() => copiedEmail = null);
                                      }
                                    });
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Remove contact',
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppTheme.errorRed),
                                  onPressed: () async {
                                    final confirm = await showBlurredDialog<bool>(
                                      context: ctx,
                                      builder: (dCtx) => AlertDialog(
                                        title: const Text('Delete Contact?', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
                                        content: Text('Remove "${contact.email}" from saved contacts?', style: const TextStyle(fontFamily: 'Inter')),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(dCtx, false),
                                            child: const Text('Cancel', style: TextStyle(fontFamily: 'Inter', color: AppTheme.textMid)),
                                          ),
                                          ElevatedButton(
                                            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.errorRed, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                                            onPressed: () => Navigator.pop(dCtx, true),
                                            child: const Text('Delete', style: TextStyle(fontFamily: 'Inter', color: Colors.white)),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirm != true) return;
                                    await StorageService.deleteContact(contact.email);
                                    if (!mounted) return;
                                    setState(() => _contacts.removeWhere((c) => c.email == contact.email));
                                    if (!popupCtx.mounted) return;
                                    setPopupState(() => group.removeWhere((c) => c.email == contact.email));
                                    if (group.isEmpty) {
                                      Navigator.pop(popupCtx);
                                    }
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: copiedEmail == null
                          ? const SizedBox.shrink()
                          : Container(
                              key: ValueKey(copiedEmail),
                              margin: const EdgeInsets.only(top: 10),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceBg(ctx),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.45)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.check_circle_rounded, size: 16, color: AppTheme.successGreen),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Copied $copiedEmail',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.textPrimary(ctx),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    copiedTimer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filteredContacts;
    final dateGroups = _groupByDate(visible);
    final dateEntries = dateGroups.entries.toList();
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
    const filters = ['All', 'Single', 'Multiple', 'PDF'];

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: AppTheme.cardBg(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Saved Contacts',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                        Text(
                          '${visible.length} of ${_contacts.length} saved • ${dateEntries.length} ${dateEntries.length == 1 ? 'day' : 'days'}',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            color: AppTheme.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Sort',
                    icon: Icon(Icons.sort_rounded, color: AppTheme.textSecondary(context), size: 20),
                    position: PopupMenuPosition.under,
                    onSelected: (val) => setState(() => _sortMode = val),
                    itemBuilder: (_) => ['Recent', 'A-Z', 'Z-A']
                        .map((m) => PopupMenuItem(
                              value: m,
                              child: Row(
                                children: [
                                  Icon(
                                    _sortMode == m ? Icons.check_rounded : Icons.sort_by_alpha_rounded,
                                    size: 16,
                                    color: _sortMode == m ? accent : AppTheme.textSecondary(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(m, style: const TextStyle(fontFamily: 'Inter', fontSize: 13)),
                                ],
                              ),
                            ))
                        .toList(),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: AppTheme.textSecondary(context)),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Search email...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 16),
                                onPressed: () => _searchCtrl.clear(),
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _openDateCalendar,
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: _dateSearchCtrl.text.isNotEmpty ? accent : AppTheme.surfaceBg(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _dateSearchCtrl.text.isNotEmpty ? accent : AppTheme.border(context),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.calendar_month_rounded,
                            size: 16,
                            color: _dateSearchCtrl.text.isNotEmpty ? Colors.white : accent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _dateSearchCtrl.text.isNotEmpty ? _dateSearchCtrl.text : 'Calendar',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _dateSearchCtrl.text.isNotEmpty
                                  ? Colors.white
                                  : AppTheme.textPrimary(context),
                            ),
                          ),
                          if (_dateSearchCtrl.text.isNotEmpty) ...[
                            const SizedBox(width: 5),
                            GestureDetector(
                              onTap: () => _dateSearchCtrl.clear(),
                              child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: filters.map((f) {
                    final selected = _selectedFilter == f;
                    final count = _countFor(f);
                    final label = f == 'PDF' ? 'File' : f;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          '$label ($count)',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: selected ? Colors.white : AppTheme.textPrimary(context),
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppTheme.primaryBlue,
                        backgroundColor: AppTheme.surfaceBg(context),
                        side: BorderSide(color: selected ? AppTheme.primaryBlue : AppTheme.border(context)),
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _selectedFilter = f),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _availableDates.map((dKey) {
                    final selected = _selectedDateFilter == dKey;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          dKey,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: selected ? Colors.white : AppTheme.textPrimary(context),
                          ),
                        ),
                        selected: selected,
                        selectedColor: accent,
                        backgroundColor: AppTheme.surfaceBg(context),
                        side: BorderSide(color: selected ? accent : AppTheme.border(context)),
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _selectedDateFilter = dKey),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 10),
              Divider(color: AppTheme.border(context), height: 1),
              const SizedBox(height: 10),
              Expanded(
                child: () {
                  final query = _searchCtrl.text.trim();
                  if (query.isNotEmpty) {
                    final matches = _filteredContacts;
                    if (matches.isEmpty) {
                      return Center(
                        child: Text(
                          'No contacts match "$_selectedFilter" for "$query".',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textSecondary(context)),
                        ),
                      );
                    }
                    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
                    return RepaintBoundary(
                      child: ListView.separated(
                        physics: const BouncingScrollPhysics(),
                        cacheExtent: 600,
                        itemCount: matches.length,
                        separatorBuilder: (_, __) => Divider(color: AppTheme.border(context), height: 1),
                      itemBuilder: (_, i) {
                        final contact = matches[i];
                        final sources = contact.sources.toList()..sort();
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                child: Text(
                                  contact.email[0].toUpperCase(),
                                  style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 12.5),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _highlightedEmailText(context, contact.email, query, accent),
                                    if (contact.savedDate != null || sources.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 5,
                                        runSpacing: 4,
                                        children: [
                                          if (contact.savedDate != null)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppTheme.surfaceBg(context),
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: AppTheme.border(context)),
                                              ),
                                              child: Text(
                                                contact.savedTime != null
                                                    ? '${contact.savedDate} • ${contact.savedTime}'
                                                    : contact.savedDate!,
                                                style: TextStyle(
                                                  fontFamily: 'Inter',
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppTheme.textSecondary(context),
                                                ),
                                              ),
                                            ),
                                          ...sources.map((s) {
                                            final c = _sourceColor(s);
                                            return Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: c.withValues(alpha: 0.12),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                s,
                                                style: TextStyle(fontFamily: 'Inter', fontSize: 10.5, fontWeight: FontWeight.w700, color: c),
                                              ),
                                            );
                                          }),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Copy email',
                                icon: Icon(Icons.copy_rounded, size: 17, color: AppTheme.textSecondary(context)),
                                onPressed: () => Clipboard.setData(ClipboardData(text: contact.email)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    );
                  }
                  return dateEntries.isEmpty
                    ? Center(
                        child: Text(
                          _contacts.isEmpty
                              ? 'No saved contacts yet.\nEmails from Single, Multiple & PDF schedules appear here.'
                              : 'No contacts match "$_selectedFilter"${_searchCtrl.text.isNotEmpty ? ' for "${_searchCtrl.text}"' : ''}.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textSecondary(context)),
                        ),
                      )
                    : ListView.separated(
                        physics: const BouncingScrollPhysics(),
                        itemCount: dateEntries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final entry = dateEntries[i];
                          final dateKey = entry.key;
                          final group = entry.value;
                          final day = dateKey == 'Earlier' ? '' : DateHelpers.weekdayName(dateKey);
                          final dateLabel = day.isNotEmpty ? '$dateKey ($day)' : dateKey;
                          final latestTime = group.map((c) => c.savedTime).whereType<String>().firstOrNull;
                          final groupSources = group.expand((c) => c.sources).toSet().toList()..sort();

                          return Material(
                            color: AppTheme.surfaceBg(context),
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openDateContactsPopup(dateKey, group),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppTheme.border(context)),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(Icons.calendar_month_rounded, size: 19, color: accent),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  dateLabel,
                                                  style: TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppTheme.textPrimary(context),
                                                  ),
                                                ),
                                              ),
                                              if (latestTime != null) ...[
                                                const SizedBox(width: 8),
                                                Text(
                                                  latestTime,
                                                  style: TextStyle(
                                                    fontFamily: 'Inter',
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w500,
                                                    color: AppTheme.textSecondary(context),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          if (groupSources.isNotEmpty) ...[
                                            const SizedBox(height: 5),
                                            Wrap(
                                              spacing: 5,
                                              runSpacing: 4,
                                              children: groupSources.map((s) {
                                                final c = _sourceColor(s);
                                                return Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                                  decoration: BoxDecoration(
                                                    color: c.withValues(alpha: 0.12),
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    s,
                                                    style: TextStyle(fontFamily: 'Inter', fontSize: 10, fontWeight: FontWeight.w700, color: c),
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        '${group.length}',
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: AppTheme.textSecondary(context)),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      );
                }(),
              ),
            ],
          ),
        ),
      ),
    ).animate().scale(duration: 250.ms, curve: Curves.easeOutBack).fade();
  }
}

class _MultiDayChipsStrip extends StatefulWidget {
  final List<MultiDayPlanDay> days;
  final int gap;
  final int? ongoingDayNum;
  final Color accentColor;
  final String Function(int) fmtMin;
  final ValueChanged<int>? onTapDay;

  const _MultiDayChipsStrip({
    required this.days,
    required this.gap,
    required this.ongoingDayNum,
    required this.accentColor,
    required this.fmtMin,
    this.onTapDay,
  });

  @override
  State<_MultiDayChipsStrip> createState() => _MultiDayChipsStripState();
}

class _MultiDayChipsStripState extends State<_MultiDayChipsStrip> {
  late final ScrollController _ctrl;
  final GlobalKey _viewportKey = GlobalKey();
  late List<GlobalKey> _chipKeys;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _userScrolled = false;

  double _targetOffset() {
    if (!_ctrl.hasClients) return 0;
    final maxExtent = _ctrl.position.maxScrollExtent;
    if (widget.ongoingDayNum == null) return 0;
    final idx = widget.days.indexWhere((d) => d.dayNumber == widget.ongoingDayNum);
    if (idx < 0 || idx >= _chipKeys.length) return 0;
    final chipCtx = _chipKeys[idx].currentContext;
    final viewportCtx = _viewportKey.currentContext;
    final chipBox = chipCtx?.findRenderObject() as RenderBox?;
    final viewportBox = viewportCtx?.findRenderObject() as RenderBox?;
    if (chipBox == null || viewportBox == null || !chipBox.hasSize || !viewportBox.hasSize) {
      return 0;
    }
    final chipCenterInScroll = chipBox.localToGlobal(Offset.zero, ancestor: viewportBox).dx +
        _ctrl.offset +
        chipBox.size.width / 2;
    return (chipCenterInScroll - viewportBox.size.width / 2).clamp(0.0, maxExtent);
  }

  void _centerOngoingChip({bool animate = true}) {
    if (!mounted || !_ctrl.hasClients) return;
    final target = _targetOffset();
    if (animate) {
      if ((_ctrl.offset - target).abs() > 4) {
        _ctrl.animateTo(target, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
      }
    } else {
      _ctrl.jumpTo(target);
    }
    _updateScrollIndicators();
  }

  void _updateScrollIndicators() {
    if (!_ctrl.hasClients || !mounted) return;
    final pos = _ctrl.position;
    final left = pos.pixels > 4;
    final right = pos.pixels < (pos.maxScrollExtent - 4);
    if (left != _canScrollLeft || right != _canScrollRight) {
      setState(() {
        _canScrollLeft = left;
        _canScrollRight = right;
      });
    }
  }

  void _nudgeScroll(double delta) {
    if (!_ctrl.hasClients) return;
    _userScrolled = true;
    final target = (_ctrl.offset + delta).clamp(0.0, _ctrl.position.maxScrollExtent);
    _ctrl.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
  }

  @override
  void initState() {
    super.initState();
    _chipKeys = List.generate(widget.days.length, (_) => GlobalKey());
    _ctrl = ScrollController();
    _ctrl.addListener(_updateScrollIndicators);
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerOngoingChip(animate: false));
  }

  @override
  void didUpdateWidget(covariant _MultiDayChipsStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.days.length != widget.days.length) {
      _chipKeys = List.generate(widget.days.length, (_) => GlobalKey());
    }
    if (!_userScrolled &&
        (oldWidget.ongoingDayNum != widget.ongoingDayNum ||
            oldWidget.days.length != widget.days.length)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _centerOngoingChip(animate: true));
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollIndicators());
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_updateScrollIndicators);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: Row(
        children: [
          if (_canScrollLeft)
            GestureDetector(
              onTap: () => _nudgeScroll(-140),
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(Icons.chevron_left_rounded, size: 17, color: widget.accentColor),
              ),
            ),
          Expanded(
            key: _viewportKey,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollStartNotification && n.dragDetails != null) {
                  _userScrolled = true;
                }
                return false;
              },
              child: SingleChildScrollView(
                controller: _ctrl,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int idx = 0; idx < widget.days.length; idx++) ...[
                      if (idx > 0) const SizedBox(width: 6),
                      () {
                        final d = widget.days[idx];
                        final dayCount = d.items.length;
                        final dayMin = widget.gap <= 0 ? 1 : (dayCount - 1).clamp(0, dayCount) * widget.gap;
                        final doneInDay = d.items.where((i) => i.status == 'sent' || i.status == 'failed').length;
                        final isDayDone = dayCount > 0 && doneInDay >= dayCount;
                        final isDayOngoing = !isDayDone && d.dayNumber == widget.ongoingDayNum;

                        final Color chipColor = isDayDone
                            ? AppTheme.successGreen
                            : (isDayOngoing ? widget.accentColor : AppTheme.textLight);
                        final String chipText = isDayDone
                            ? '✓ Day ${d.dayNumber}: ${widget.fmtMin(dayMin)} Done'
                            : (isDayOngoing
                                ? '● Day ${d.dayNumber}: ${widget.fmtMin(dayMin)} Ongoing'
                                : 'Day ${d.dayNumber}: ${widget.fmtMin(dayMin)}');

                        return GestureDetector(
                          key: _chipKeys[idx],
                          onTap: widget.onTapDay != null ? () => widget.onTapDay!(d.dayNumber) : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: chipColor.withValues(alpha: isDayDone || isDayOngoing ? 0.12 : 0.07),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: chipColor.withValues(alpha: isDayDone || isDayOngoing ? 0.35 : 0.18),
                                width: 0.7,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              chipText,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 10,
                                fontWeight: isDayDone || isDayOngoing ? FontWeight.w700 : FontWeight.w500,
                                color: chipColor,
                              ),
                            ),
                          ),
                        );
                      }(),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (_canScrollRight)
            GestureDetector(
              onTap: () => _nudgeScroll(140),
              child: Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: widget.accentColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.chevron_right_rounded, size: 15, color: widget.accentColor),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CountdownBanner extends StatelessWidget {
  final ScheduledEmail item;
  final ValueNotifier<DateTime> nowNotifier;
  const _CountdownBanner({required this.item, required this.nowNotifier});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        nowNotifier,
        _DashboardScreenState.initialSyncNotifier,
        BackendService.cloudStatus,
      ]),
      builder: (context, _) {
        final now = nowNotifier.value;
        if (item.status == 'Success') {
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.successGreen.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, size: 15, color: AppTheme.successGreen),
                  const SizedBox(width: 6),
                  Text(
                    'Done • ${item.sentCount}/${item.recipients.length} sent',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.successGreen,
                    ),
                  ),
                ],
              ),
            ).animate().scale(begin: const Offset(0.96, 0.96), duration: 240.ms, curve: Curves.easeOutBack).fade(),
          );
        }

        if (item.status == 'Scheduled') {
          final startDt = BackendService.parseScheduleDateTime(item.scheduledDate, item.scheduledTime);
          if (startDt == null) return const SizedBox.shrink();
          final diffSec = startDt.difference(now).inSeconds;
          if (diffSec > 60) return const SizedBox.shrink();

          final isDueNow = diffSec <= 0;
          final pct = isDueNow ? 1.0 : ((60 - diffSec) / 60).clamp(0.0, 1.0);
          final isSyncing = _DashboardScreenState.initialSyncNotifier.value;
          final netStatus = BackendService.cloudStatus.value;
          final Color bannerColor = (isDueNow && netStatus == CloudStatus.offline)
              ? AppTheme.errorRed
              : AppTheme.warningAmber;
          final String label = isDueNow
              ? (netStatus == CloudStatus.offline
                  ? 'No internet connection — waiting to send'
                  : (netStatus == CloudStatus.slow
                      ? 'Net speed is slow — syncing...'
                      : (isSyncing ? 'Syncing status...' : 'Starting now...')))
              : 'Starting in ${diffSec}s';
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      (isDueNow && netStatus == CloudStatus.offline)
                          ? Icons.wifi_off_rounded
                          : Icons.timer_rounded,
                      size: 14,
                      color: bannerColor,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: bannerColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: isDueNow ? null : pct,
                    backgroundColor: bannerColor.withValues(alpha: 0.16),
                    valueColor: AlwaysStoppedAnimation<Color>(bannerColor),
                    minHeight: 4,
                  ),
                ),
              ],
            ).animate().fade(duration: 200.ms),
          );
        }

        if (SendNotificationMonitor.isActiveStatus(item.status) && item.delayMinutes > 0) {
          final nextAt = item.nextSendAt;
          if (nextAt != null) {
            final fullDiffSec = nextAt.difference(now).inSeconds;
            final isFutureDay = DateTime(nextAt.year, nextAt.month, nextAt.day)
                .isAfter(DateTime(now.year, now.month, now.day));
            if (isFutureDay || fullDiffSec > (item.delayMinutes * 60 + 90)) {
              final days = BackendService.buildMultiDayPlan(item);
              int? doneDayNum;
              int? nextDayNum;
              for (final d in days) {
                final doneInDay = d.items.where((i) => i.status == 'sent' || i.status == 'failed').length;
                if (d.items.isNotEmpty && doneInDay >= d.items.length) {
                  doneDayNum = d.dayNumber;
                } else {
                  nextDayNum ??= d.dayNumber;
                }
              }
              final bannerText = doneDayNum != null
                  ? 'Day $doneDayNum done • Next in Day ${nextDayNum ?? (doneDayNum + 1)} - ${DateHelpers.formatShortDateTime(nextAt)}'
                  : 'Next in Day ${nextDayNum ?? 1} - ${DateHelpers.formatShortDateTime(nextAt)}';
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.successGreen.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.event_available_rounded, size: 14, color: AppTheme.successGreen),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          bannerText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.successGreen,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
          }
          final rawSec = nextAt != null
              ? nextAt.difference(now).inSeconds.clamp(0, item.delayMinutes * 60)
              : (60 - now.second);
          final totalGapSec = item.delayMinutes * 60;
          final pct = totalGapSec > 0 ? ((totalGapSec - rawSec) / totalGapSec).clamp(0.0, 1.0) : 0.0;
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bolt_rounded, size: 14, color: AppTheme.primaryBlue),
                    const SizedBox(width: 4),
                    Text(
                      rawSec > 0
                          ? 'Next email in ${rawSec}s (${item.delayMinutes}m gap)'
                          : 'Sending next email now...',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryBlue,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: rawSec > 0 ? pct : null,
                    backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.14),
                    valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primaryBlue),
                    minHeight: 4,
                  ),
                ),
              ],
            ),
          );
        }

        return const SizedBox.shrink();
      },
    );
  }
}

class _DetailsDialog extends StatefulWidget {
  final ScheduledEmail email;
  final Color primaryColor;
  final ValueNotifier<List<ScheduledEmail>> historyNotifier;
  final ValueNotifier<DateTime>? nowNotifier;
  const _DetailsDialog({
    required this.email,
    required this.primaryColor,
    required this.historyNotifier,
    this.nowNotifier,
  });

  @override
  State<_DetailsDialog> createState() => _DetailsDialogState();
}

class _DetailsDialogState extends State<_DetailsDialog> {
  String? _activePanel; // null = summary, 'details' | 'template' | 'recipients'
  String? _resolvedSubjectTpl;
  String? _resolvedBodyTpl;

  @override
  void initState() {
    super.initState();
    _resolveTemplateNames();
  }

  Future<void> _resolveTemplateNames() async {
    final e = widget.email;
    if ((e.subjectTemplateName != null && e.subjectTemplateName!.trim().isNotEmpty) &&
        (e.bodyTemplateName != null && e.bodyTemplateName!.trim().isNotEmpty)) {
      return;
    }
    try {
      final all = await StorageService.getTemplates();
      String? subMatch;
      String? bodyMatch;
      for (final t in all) {
        if (t.type == 'Subject' && subMatch == null && t.content.trim() == e.subject.trim()) {
          subMatch = t.name;
        } else if (t.type == 'Body' && bodyMatch == null && t.content.trim() == e.body.trim()) {
          bodyMatch = t.name;
        }
      }
      if (mounted && (subMatch != null || bodyMatch != null)) {
        setState(() {
          _resolvedSubjectTpl = subMatch;
          _resolvedBodyTpl = bodyMatch;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final popupHeight = (screenSize.height * 0.64).clamp(380.0, 560.0);
    return ValueListenableBuilder<List<ScheduledEmail>>(
      valueListenable: widget.historyNotifier,
      builder: (context, history, _) {
        final email = history.where((e) => e.id == widget.email.id).firstOrNull ?? widget.email;
        final isActive = SendNotificationMonitor.isActiveStatus(email.status);
        final total = email.recipients.length;
        final sent = email.sentCount.clamp(0, total);
        final progress = total > 0 ? sent / total : 0.0;
        final Color statusColor = email.status == 'Success'
            ? AppTheme.successGreen
            : (email.status.startsWith('Failed')
                ? AppTheme.errorRed
                : (isActive ? AppTheme.primaryBlue : AppTheme.warningAmber));

        final startDt = BackendService.parseScheduleDateTime(email.scheduledDate, email.scheduledTime);
        final isPreStart = email.status == 'Scheduled' &&
            startDt != null &&
            startDt.difference(DateTime.now()).inSeconds <= 60;
        final isRunningOrStarting = isActive || isPreStart;

        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
          backgroundColor: AppTheme.cardBg(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: isRunningOrStarting
                  ? AppTheme.primaryBlue.withValues(alpha: 0.35)
                  : AppTheme.border(context),
            ),
          ),
          elevation: 8,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 420,
              maxHeight: popupHeight,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: ColoredBox(
                color: AppTheme.cardBg(context),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 170),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => RepaintBoundary(
                      child: ColoredBox(
                        color: AppTheme.cardBg(context),
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                    ),
                child: _activePanel == 'details'
                    ? _buildSubPanel(
                        key: const ValueKey('details'),
                        title: 'Detail Info',
                        icon: Icons.info_outline_rounded,
                        panelHeight: popupHeight,
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _infoRow(Icons.account_circle_outlined, 'Sender', email.senderEmail),
                              if (email.createdAt != null) _infoRow(Icons.add_task_rounded, 'Created On', email.createdAt!),
                              Builder(builder: (context) {
                                final wd = DateHelpers.weekdayName(email.scheduledDate);
                                return _infoRow(Icons.calendar_today_rounded, 'Date', '${email.scheduledDate}${wd.isNotEmpty ? ' ($wd)' : ''}');
                              }),
                              _infoRow(Icons.access_time_rounded, 'Time', email.scheduledTime),
                              _infoRow(Icons.category_outlined, 'Type', email.isMerged ? 'Merged File' : (email.type == 'PDF' ? 'File' : email.type)),
                              if ((email.type == 'PDF' || email.isMerged) &&
                                  email.pdfName != null &&
                                  email.pdfName!.trim().isNotEmpty)
                                _fileInfoRow(email.pdfName!),
                              if (email.type == 'Multiple' || email.type == 'PDF' || email.isMerged)
                                _infoRow(Icons.timer_outlined, 'Delay', '${email.delayMinutes} min between emails'),
                              if (email.type == 'PDF' || email.isMerged)
                                _infoRow(Icons.speed_rounded, 'Daily Limit', '${email.dailyLimit > 0 ? email.dailyLimit : 40} emails / day'),
                              _infoRow(Icons.group_rounded, 'Recipients', '${email.recipients.length} total'),
                              _infoRow(Icons.subject_rounded, 'Subject', email.subject.isEmpty ? '(No Subject)' : email.subject),
                            ],
                          ),
                        ),
                      )
                    : _activePanel == 'template'
                    ? _buildSubPanel(
                        key: const ValueKey('template'),
                        title: 'Template',
                        icon: Icons.description_outlined,
                        panelHeight: popupHeight,
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.subject_rounded, size: 15, color: AppTheme.primaryBlue),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Subject Template',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textSecondary(context),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        (email.subjectTemplateName != null && email.subjectTemplateName!.trim().isNotEmpty)
                                            ? email.subjectTemplateName!.trim()
                                            : (_resolvedSubjectTpl ?? 'Custom Subject'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.primaryBlue,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                email.subject.isEmpty ? '(No Subject)' : email.subject,
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textPrimary(context),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  const Icon(Icons.article_outlined, size: 15, color: AppTheme.primaryBlue),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Body Template',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textSecondary(context),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        (email.bodyTemplateName != null && email.bodyTemplateName!.trim().isNotEmpty)
                                            ? email.bodyTemplateName!.trim()
                                            : (_resolvedBodyTpl ?? 'Custom Body'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.primaryBlue,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              HtmlPreviewBox(
                                htmlContent: email.body.isEmpty ? '<p>(Empty body)</p>' : email.body,
                                minHeight: 160,
                              ),
                            ],
                          ),
                        ),
                      )
                    : _activePanel == 'recipients'
                        ? _buildSubPanel(
                            key: const ValueKey('recipients'),
                            title: 'Recipients (${email.recipients.length})',
                            icon: Icons.group_rounded,
                            panelHeight: popupHeight,
                            child: ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              physics: const BouncingScrollPhysics(),
                              itemCount: email.recipients.length,
                              itemBuilder: (ctx, idx) {
                                final r = email.recipients[idx];
                                final rStatus = email.recipientStatuses[r];
                                final isSent = rStatus == 'sent' || (rStatus == null && email.status == 'Success');
                                final sendDt = isSent ? email.recipientSendTimes[r] : null;
                                final timeLabel = sendDt == null
                                    ? null
                                    : DateHelpers.formatShortDateTime(
                                        sendDt,
                                        referenceDate: startDt,
                                        withSeconds: true,
                                      );
                                IconData icon;
                                Color color;
                                if (rStatus == 'sent' || (rStatus == null && email.status == 'Success')) {
                                  icon = Icons.check_circle_rounded; color = AppTheme.successGreen;
                                } else if (rStatus == 'inProcess') {
                                  icon = Icons.sync_rounded; color = AppTheme.primaryBlue;
                                } else if (rStatus != null && rStatus.startsWith('failed')) {
                                  icon = Icons.cancel_rounded; color = AppTheme.errorRed;
                                } else {
                                  icon = Icons.radio_button_unchecked_rounded; color = AppTheme.textLight;
                                }
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 28, height: 28,
                                        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
                                        child: Icon(icon, size: 16, color: color),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(r, style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textPrimary(context))),
                                      ),
                                      if (timeLabel != null) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: color.withValues(alpha: 0.10),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            timeLabel,
                                            style: TextStyle(
                                              fontFamily: 'Inter',
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: rStatus == 'sent' || (rStatus == null && email.status == 'Success')
                                                  ? AppTheme.successGreen
                                                  : AppTheme.textSecondary(ctx),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                          )
                        : Padding(
                            key: const ValueKey('summary'),
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                            child: SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              (email.scheduleName != null && email.scheduleName!.isNotEmpty) ? email.scheduleName! : 'Schedule Details',
                                              style: TextStyle(fontFamily: 'Outfit', fontSize: 19, fontWeight: FontWeight.w700, color: AppTheme.textPrimary(context)),
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(color: AppTheme.primaryBlue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
                                                  child: Text(
                                                    email.isMerged ? 'Merged File' : (email.type == 'PDF' ? 'File' : email.type),
                                                    style: const TextStyle(fontFamily: 'Inter', fontSize: 11, color: AppTheme.primaryBlue, fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                                                  child: Text(email.status, style: TextStyle(fontFamily: 'Inter', fontSize: 11, color: statusColor, fontWeight: FontWeight.w700)),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(icon: const Icon(Icons.close, color: AppTheme.textMid), onPressed: () => Navigator.pop(context)),
                                    ],
                                  ),
                                  if (widget.nowNotifier != null) ...[
                                    const SizedBox(height: 10),
                                    _CountdownBanner(item: email, nowNotifier: widget.nowNotifier!),
                                  ],
                                  if (isActive && total > 0) ...[
                                    const SizedBox(height: 10),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text('Live Sending Progress', style: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primaryBlue)),
                                        Text('$sent / $total (${(progress * 100).toStringAsFixed(0)}%)', style: const TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue)),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: progress > 0 ? progress : null,
                                        backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.14),
                                        valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primaryBlue),
                                        minHeight: 6,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  _infoRow(Icons.account_circle_outlined, 'Sender', email.senderEmail),
                                  if (!isRunningOrStarting) ...[
                                    if (email.createdAt != null) _infoRow(Icons.add_task_rounded, 'Created On', email.createdAt!),
                                    Builder(builder: (context) {
                                      final wd = DateHelpers.weekdayName(email.scheduledDate);
                                      return _infoRow(Icons.calendar_today_rounded, 'Date', '${email.scheduledDate}${wd.isNotEmpty ? ' ($wd)' : ''}');
                                    }),
                                    if (email.completedAt != null) ...[
                                      _infoRow(Icons.play_circle_outline_rounded, 'Started', '${email.scheduledDate} • ${email.scheduledTime}'),
                                      _infoRow(Icons.check_circle_outline_rounded, 'Completed', '${DateHelpers.formatDmy(email.completedAt!)} • ${DateHelpers.formatTime(email.completedAt!, withSeconds: true)}'),
                                    ] else
                                      _infoRow(Icons.access_time_rounded, 'Time', email.scheduledTime),
                                    if (email.type == 'PDF' || email.isMerged) ...[
                                      if (email.pdfName != null && email.pdfName!.trim().isNotEmpty)
                                        _fileInfoRow(email.pdfName!),
                                      _infoRow(Icons.speed_rounded, 'Daily Limit', '${email.dailyLimit > 0 ? email.dailyLimit : 40} emails / day'),
                                    ],
                                  ],
                                  if (email.type == 'Multiple' || email.type == 'PDF' || email.isMerged)
                                    _infoRow(Icons.timer_outlined, 'Delay', '${email.delayMinutes} min between emails'),
                                  if (email.resentAt != null || (email.scheduleName?.contains('(Resend)') ?? false)) ...[
                                    const SizedBox(height: 6),
                                    Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 10),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue.withValues(alpha: 0.06),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.22)),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Row(
                                            children: [
                                              Icon(Icons.replay_circle_filled_rounded, size: 15, color: AppTheme.primaryBlue),
                                              SizedBox(width: 6),
                                              Text(
                                                'Resend Details',
                                                style: TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          if (email.resentAt != null)
                                            _infoRow(Icons.history_rounded, 'Resent On', email.resentAt!),
                                          _infoRow(Icons.play_circle_outline_rounded, 'Start', '${email.scheduledDate} • ${email.scheduledTime}'),
                                          if (email.completedAt != null)
                                            _infoRow(Icons.check_circle_outline_rounded, 'End', '${DateHelpers.formatDmy(email.completedAt!)} • ${DateHelpers.formatTime(email.completedAt!, withSeconds: true)}'),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (isRunningOrStarting) ...[
                                    _panelTrigger(
                                      icon: Icons.info_outline_rounded,
                                      label: 'Detail Info',
                                      highlighted: true,
                                      onTap: () => setState(() => _activePanel = 'details'),
                                    ),
                                    const SizedBox(height: 10),
                                  ] else ...[
                                    _infoRow(Icons.subject_rounded, 'Subject', email.subject.isEmpty ? '(No Subject)' : email.subject),
                                    const SizedBox(height: 8),
                                  ],
                                  _panelTrigger(
                                    icon: Icons.description_outlined,
                                    label: 'Template',
                                    onTap: () => setState(() => _activePanel = 'template'),
                                  ),
                                  const SizedBox(height: 10),
                                  _panelTrigger(
                                    icon: Icons.group_rounded,
                                    label: 'Recipients (${email.recipients.length})',
                                    highlighted: true,
                                    onTap: () => setState(() => _activePanel = 'recipients'),
                                  ),
                                  if ((email.type == 'PDF' || email.isMerged) &&
                                      email.dailyLimit > 0 &&
                                      email.recipients.length > email.dailyLimit) ...[
                                    const SizedBox(height: 10),
                                    _panelTrigger(
                                      icon: Icons.calendar_view_day_rounded,
                                      label: 'Days Plan (${(email.recipients.length / email.dailyLimit).ceil()} days • ${email.dailyLimit}/day)',
                                      highlighted: true,
                                      onTap: () => showMultiDayPlanDialog(context, email: email),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
              ),
            ),
            ),
            ),
          ),
        );
      },
    );
  }

  Widget _panelTrigger({
    required IconData icon,
    required String label,
    bool highlighted = false,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: highlighted ? AppTheme.primaryBlue.withValues(alpha: 0.06) : AppTheme.surfaceBg(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: highlighted ? AppTheme.primaryBlue.withValues(alpha: 0.3) : AppTheme.border(context)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppTheme.primaryBlue),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: const TextStyle(fontFamily: 'Outfit', fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue)),
            ),
            const Icon(Icons.open_in_full_rounded, color: AppTheme.primaryBlue, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildSubPanel({
    required Key key,
    required String title,
    required IconData icon,
    required double panelHeight,
    required Widget child,
  }) {
    return SizedBox(
      key: key,
      height: panelHeight,
      child: Padding(
        padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.primaryBlue),
                onPressed: () => setState(() => _activePanel = null),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
              const SizedBox(width: 10),
              Icon(icon, size: 18, color: AppTheme.primaryBlue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: TextStyle(fontFamily: 'Outfit', fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textPrimary(context))),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: AppTheme.textMid),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surfaceBg(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border(context)),
              ),
              child: child,
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _fileInfoRow(String rawName) {
    final files = parseAttachedFileNames(rawName);
    final displayText = files.isEmpty ? rawName.trim() : files.join(', ');
    final first = files.isNotEmpty ? files.first : displayText;
    final ext = first.contains('.') ? first.split('.').last.toUpperCase() : 'FILE';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.insert_drive_file_rounded, size: 20, color: AppTheme.textSecondary(context)),
          const SizedBox(width: 16),
          SizedBox(
            width: 72,
            child: Text('File', style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textSecondary(context))),
          ),
          const SizedBox(width: 8),
          if (files.length > 1)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showAttachedFilesDialog(context, rawName),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.28)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.folder_copy_rounded, size: 14, color: AppTheme.primaryBlue),
                    const SizedBox(width: 6),
                    Text(
                      '${files.length} Files • View All',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryBlue,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, size: 16, color: AppTheme.primaryBlue),
                  ],
                ),
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                ext,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 10.5, fontWeight: FontWeight.w800, color: AppTheme.primaryBlue),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary(context),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    final wrapToNextLine = value.contains('@') && value.length > 24;
    final valueStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppTheme.textPrimary(context),
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: wrapToNextLine
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 20, color: AppTheme.textSecondary(context)),
                    const SizedBox(width: 16),
                    Text(label, style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textSecondary(context))),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(left: 36),
                  child: SelectableText(value, style: valueStyle),
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: AppTheme.textSecondary(context)),
                const SizedBox(width: 16),
                SizedBox(width: 72, child: Text(label, style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textSecondary(context)))),
                const SizedBox(width: 8),
                Expanded(child: Text(value, style: valueStyle)),
              ],
            ),
    );
  }

}


// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
//  SCHEDULE MODAL
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
class _ScheduleModal extends StatefulWidget {
  final ScheduledEmail? editEmail;
  final bool isDraft;
  final Set<String> existingScheduleNames;
  final List<ScheduledEmail> existingDrafts;
  final VoidCallback? onDraftChanged;
  final void Function(ScheduledEmail draft)? onOpenDraft;
  const _ScheduleModal({
    this.editEmail,
    this.isDraft = false,
    this.existingScheduleNames = const {},
    this.existingDrafts = const [],
    this.onDraftChanged,
    this.onOpenDraft,
  });

  @override
  State<_ScheduleModal> createState() => _ScheduleModalState();
}

class _ScheduleModalState extends State<_ScheduleModal>
    with WidgetsBindingObserver {
  late String _sendType;
  final _senderController = TextEditingController();
  List<String> _suggestedSenders = [];
  bool _isAuthenticated = false;
  bool _isAuthenticating = false; // Shows spinner while Google sign-in is in progress
  late final GoogleSignIn _googleSignIn = GoogleSignIn(
    clientId: (kIsWeb || (!kIsWeb && Platform.isMacOS)) && AppConfig.googleWebClientId.isNotEmpty
        ? AppConfig.googleWebClientId
        : null,
    serverClientId: (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) && AppConfig.googleWebClientId.isNotEmpty
        ? AppConfig.googleWebClientId
        : null,
    forceCodeForRefreshToken: true,
    scopes: const ['email', 'https://www.googleapis.com/auth/gmail.send'],
  );

  final _scheduleNameController = TextEditingController();

  List<TemplateItem> _savedSubjects = [];
  List<TemplateItem> _savedBodies = [];
  bool _useSavedFormat = false;
  bool _previewBody = false;
  int _lastBodyLen = 0;
  TemplateItem? _selectedSubject;
  TemplateItem? _selectedBody;

  final _singleEmailController = TextEditingController();
  final _singleEmailFocusNode = FocusNode();
  List<TextEditingController> _emailControllers = [TextEditingController()];
  List<FocusNode> _emailFocusNodes = [FocusNode()];
  final Map<TextEditingController, int> _multiPrevLengths = {};
  String? _pdfPath;
  List<String> _pdfEmails = [];
  final List<({String name, List<String> emails})> _uploadedSources = [];
  bool _isExtractingFiles = false;

  final _subjectController = TextEditingController();
  final _bodyController = TextEditingController();
  final _dailyLimitController = TextEditingController(text: '40');
  final _dateController = TextEditingController();
  final _timeController = TextEditingController();
  bool _isAm = true;
  int _delayMinutes = 2; // Default 2 min between emails (anti-spam)
  bool _isCustomDelay = false;
  final _customDelayController = TextEditingController();
  String? _delayMsg;
  String? _senderMsg; bool _isSenderErr = false;
  String? _recipientMsg; bool _isRecipientErr = false;
  String? _dateMsg; bool _isDateErr = false;
  String? _scheduleNameMsg; bool _isScheduleNameErr = false;
  String? _subjectMsg; bool _isSubjectErr = false;
  String? _bodyMsg; bool _isBodyErr = false;
  String? _dailyLimitMsg; bool _isDailyLimitErr = false;
  bool _showPdfEmails = false;
  // For inline adding & editing of PDF emails
  final TextEditingController _addPdfEmailController = TextEditingController();
  final List<TextEditingController> _pdfEmailControllers = [];
  bool _isPdfEmailEditing = false;
  int _currentSenderUsage = 0;
  Map<String, int> _reservedByDate = {};
  bool _dateQuotaFull = false;
  bool _isSubmitting = false;
  bool _savedOrSubmitted = false;
  bool _isScheduleNameDuplicate = false;
  late final String _draftId = (widget.isDraft && widget.editEmail != null)
      ? widget.editEmail!.id
      : 'draft_${DateTime.now().millisecondsSinceEpoch}';
  Timer? _senderLookupDebounce;
  VideoPlayerController? _scheduleVideoCtrl;

  bool get _isStartedEditLocked =>
      widget.editEmail != null && !widget.isDraft && widget.editEmail!.sentCount > 0;

  bool get _isDraftNameLocked =>
      _isStartedEditLocked ||
      (widget.isDraft && (widget.editEmail?.scheduleName?.trim().isNotEmpty ?? false));

  bool get _isActiveScheduleNameConflict {
    if (widget.editEmail != null || widget.isDraft) return false;
    final norm = _scheduleNameController.text.trim().toLowerCase();
    if (norm.isEmpty) return false;
    final draftNames = widget.existingDrafts
        .map((d) => d.scheduleName?.trim().toLowerCase() ?? '')
        .toSet();
    return widget.existingScheduleNames.contains(norm) && !draftNames.contains(norm);
  }

  bool get _isNewScheduleNameReady {
    if (widget.editEmail != null || widget.isDraft) return true;
    return _scheduleNameController.text.trim().isNotEmpty && !_isActiveScheduleNameConflict;
  }

  void _onScheduleNameChanged() {
    if (_isDraftNameLocked) return;
    final norm = _scheduleNameController.text.trim().toLowerCase();
    final dup = norm.isNotEmpty && widget.existingScheduleNames.contains(norm);
    if (dup != _isScheduleNameDuplicate || _scheduleNameMsg != null) {
      setState(() {
        _isScheduleNameDuplicate = dup;
        if (dup) {
          _scheduleNameMsg = null;
          _isScheduleNameErr = false;
        }
      });
    } else {
      // Rebuild to show/hide live uniqueness badge as user types
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
      VideoPreloader.obtain('assets/scheduling_loader.mp4').then((ctrl) {
        if (mounted) _scheduleVideoCtrl = ctrl;
      });
    }
    _loadSenders();
    _loadTemplates();
    _senderController.addListener(_onSenderChanged);
    _dateController.addListener(_onSenderChanged); // recompute when date changes
    _timeController.addListener(_validateDateTimeRealtime);
    _scheduleNameController.addListener(_onScheduleNameChanged);
    if (widget.editEmail != null) {
      final e = widget.editEmail!;
      _sendType = e.type;
      _senderController.text = e.senderEmail;
      _isAuthenticated = !widget.isDraft;
      _subjectController.text = e.subject;
      _bodyController.text = e.body;
      _lastBodyLen = e.body.length;
      _previewBody = RegExp(r'<[a-zA-Z][^>]*>').hasMatch(e.body);
      _dateController.text = e.scheduledDate;
      _isAm = e.scheduledTime.isEmpty || e.scheduledTime.contains('AM');
      _timeController.text = e.scheduledTime.replaceAll(RegExp(r' AM| PM'), '');
      if (_sendType == 'Single') {
        _singleEmailController.text = e.recipients.isNotEmpty ? e.recipients.first : '';
      } else if (_sendType == 'Multiple') {
        _emailControllers = e.recipients.isNotEmpty
            ? e.recipients.map((r) => TextEditingController(text: r)).toList()
            : [TextEditingController()];
        _emailFocusNodes = List.generate(_emailControllers.length, (_) => FocusNode());
      } else if (_sendType == 'PDF') {
        _pdfPath = e.pdfName ?? (e.recipients.isNotEmpty ? 'Extracted (${e.recipients.length} emails)' : null);
        _pdfEmails = List<String>.from(e.recipients);
        if (_pdfEmails.isNotEmpty) {
          _uploadedSources.add((
            name: _pdfPath ?? 'Uploaded list',
            emails: List<String>.from(_pdfEmails),
          ));
          for (final addr in _pdfEmails) {
            _pdfEmailControllers.add(TextEditingController(text: addr));
          }
        }
        _dailyLimitController.text = e.dailyLimit > 0 ? e.dailyLimit.toString() : '40';
      }
      _delayMinutes = e.delayMinutes;
      if (!const [2, 4, 6, 8].contains(_delayMinutes) && _delayMinutes > 0) {
        _isCustomDelay = true;
        _customDelayController.text = '$_delayMinutes';
      }
      _scheduleNameController.text = e.scheduleName ?? '';
      _isScheduleNameDuplicate = !_isDraftNameLocked &&
          _scheduleNameController.text.trim().isNotEmpty &&
          widget.existingScheduleNames.contains(_scheduleNameController.text.trim().toLowerCase());
    } else {
      _sendType = 'Single';
    }
  }

  Future<void> _loadTemplates() async {
    final templates = await StorageService.getTemplates();
    setState(() {
      _savedSubjects = templates.where((t) => t.type == 'Subject').toList();
      _savedBodies = templates.where((t) => t.type == 'Body').toList();
    });
  }

  Future<void> _loadSenders() async {
    final s = await StorageService.getSenderEmails();
    if (!mounted) return;
    final current = _senderController.text.trim().toLowerCase();
    setState(() {
      _suggestedSenders = s;
      if (current.isNotEmpty && s.any((e) => e.toLowerCase() == current)) {
        _isAuthenticated = true;
      }
    });
  }

  static const String _weekendDateErr = 'Multiple & PDF schedules cannot run on Saturday or Sunday.';
  static const String _pastTimeErr = 'Selected time has already passed. Choose an upcoming time.';

  void _validateDateTimeRealtime() {
    if (!mounted) return;
    final typedDate = _dateController.text.trim();
    final typedTime = _timeController.text.trim();
    final weekendBlocked = _sendType != 'Single' && DateHelpers.isWeekendDmy(typedDate);
    if (weekendBlocked) {
      if (_dateMsg != _weekendDateErr || !_isDateErr) {
        setState(() {
          _dateMsg = _weekendDateErr;
          _isDateErr = true;
        });
      }
      return;
    }
    if (DateHelpers.parseDmy(typedDate) != null && typedTime.length == 5) {
      if (!DateHelpers.isFutureDmyTime(typedDate, typedTime, _isAm)) {
        if (_dateMsg != _pastTimeErr || !_isDateErr) {
          setState(() {
            _dateMsg = _pastTimeErr;
            _isDateErr = true;
          });
        }
        return;
      }
    }
    if (_isDateErr && (_dateMsg == _weekendDateErr || _dateMsg == _pastTimeErr)) {
      setState(() {
        _dateMsg = null;
        _isDateErr = false;
      });
    }
  }

  void _onSenderChanged() {
    _senderLookupDebounce?.cancel();
    _validateDateTimeRealtime();
    final email = _senderController.text.trim().toLowerCase();
    final alreadyAuthed = email.isNotEmpty && _suggestedSenders.any((s) => s.toLowerCase() == email);
    if (alreadyAuthed && !_isAuthenticated && mounted) {
      setState(() => _isAuthenticated = true);
    }
    if (!_isValidEmail(email)) {
      if (mounted) {
        setState(() {
          _currentSenderUsage = 0;
          _dateQuotaFull = false;
        });
      }
      return;
    }
    _senderLookupDebounce = Timer(const Duration(milliseconds: 250), () async {
      int sentToday = 0;
      Map<String, int> reservedByDate = {};
      try {
        final (limits, campaigns) = await (
          BackendService.fetchDailyLimits(),
          BackendService.fetchCampaigns().catchError((_) => <ScheduledEmail>[]),
        ).wait;
        sentToday = limits[email] ?? 0;
        reservedByDate = BackendService.computeSenderReservedByDate(
          campaigns,
          email,
          excludeCampaignId: widget.editEmail?.id,
        );
      } catch (_) {}
      final todayDmy = DateHelpers.todayDmy();
      final selectedDate = _dateController.text.trim().isEmpty
          ? todayDmy
          : _dateController.text.trim();
      final reservedOnToday = reservedByDate[todayDmy] ?? 0;
      if (sentToday > reservedOnToday) {
        reservedByDate[todayDmy] = sentToday;
      }
      final usedOnSelected = reservedByDate[selectedDate] ?? 0;
      if (mounted) {
        setState(() {
          _reservedByDate = reservedByDate;
          _currentSenderUsage = usedOnSelected;
          _dateQuotaFull = usedOnSelected >= 50;
        });
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      // Detach IME cleanly before backgrounding so Android never leaves a blank keyboard gap on return.
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      if (state == AppLifecycleState.paused && !_savedOrSubmitted && (widget.isDraft || widget.editEmail == null)) {
        unawaited(_autoSaveDraftIfNeeded());
      }
    } else if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (MediaQuery.viewInsetsOf(context).bottom == 0) {
          FocusManager.instance.primaryFocus?.unfocus();
          SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _senderLookupDebounce?.cancel();
    _senderController.dispose();
    _scheduleNameController.dispose();
    _addPdfEmailController.dispose();
    _singleEmailController.dispose();
    _singleEmailFocusNode.dispose();
    for (var c in _emailControllers) c.dispose();
    for (var f in _emailFocusNodes) f.dispose();
    for (var c in _pdfEmailControllers) c.dispose();
    _subjectController.dispose();
    _bodyController.dispose();
    _dailyLimitController.dispose();
    _dateController.dispose();
    _timeController.dispose();
    _customDelayController.dispose();
    super.dispose();
  }

  Future<void> _authenticateWithGoogle(String currentEmail) async {
    if (!_isValidEmail(currentEmail)) {
      _showMsg('sender', 'Please enter a valid Sender Email first.');
      return;
    }
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      _showMsg(
        'sender',
        'Connect this Gmail sender once on Android, iOS, macOS, or Web — once linked, Windows manages schedules in the Cloud automatically.',
      );
      return;
    }
    setState(() => _isAuthenticating = true);
    try {
      // Force sign-out first so user can choose the correct account
      await _googleSignIn.signOut();
      final account = await _googleSignIn.signIn();
      if (account != null) {
        final authCode = account.serverAuthCode;
        if (authCode == null || authCode.isEmpty) {
          if (mounted) setState(() => _isAuthenticating = false);
          _showMsg('sender', 'Missing Google offline auth code. Please retry Google Sign-In.');
          return;
        }
        await BackendService.exchangeServerAuthCode(authCode);
        if (mounted) {
          setState(() {
            _isAuthenticated = true;
            _isAuthenticating = false;
            _senderController.text = account.email;
          });
        }
        await StorageService.saveSenderEmail(account.email);
        _showMsg('sender', 'Cloud connected as ${account.email}!', isError: false);
      } else {
        if (mounted) setState(() => _isAuthenticating = false);
      }
    } catch (e) {
      if (mounted) setState(() => _isAuthenticating = false);
      _showMsg('sender', 'Authentication failed: $e');
    }
  }

  bool _isValidEmail(String e) =>
      RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$').hasMatch(e.trim());

  void _rebuildPdfListFromSources({Set<String> preserveManual = const {}}) {
    final seen = <String>{};
    final merged = <String>[];
    for (final src in _uploadedSources) {
      for (final e in src.emails) {
        final lower = e.trim().toLowerCase();
        if (lower.isNotEmpty && seen.add(lower)) merged.add(lower);
      }
    }
    for (final e in preserveManual) {
      final lower = e.trim().toLowerCase();
      if (lower.isNotEmpty && seen.add(lower)) merged.add(lower);
    }
    for (final c in _pdfEmailControllers) {
      c.dispose();
    }
    _pdfEmailControllers.clear();
    for (final e in merged) {
      _pdfEmailControllers.add(TextEditingController(text: e));
    }
    _pdfEmails = merged;
    _isPdfEmailEditing = false;
    if (_uploadedSources.isEmpty) {
      _pdfPath = null;
      _pdfEmails.clear();
      for (final c in _pdfEmailControllers) {
        c.dispose();
      }
      _pdfEmailControllers.clear();
      _showPdfEmails = false;
    } else if (_uploadedSources.length == 1) {
      _pdfPath = _uploadedSources.first.name;
    } else {
      _pdfPath = '${_uploadedSources.length} files (${_uploadedSources.map((s) => s.name).join(', ')})';
    }
  }

  Future<void> _pickFiles({bool append = false}) async {
    if (_isPdfEmailEditing && !_syncPdfEdits()) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: PdfParser.supportedExtensions,
      allowMultiple: true,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    if (mounted) setState(() => _isExtractingFiles = true);

    try {
      // Preserve any manually added emails not belonging to an existing uploaded source.
      final sourceEmailSet = {
        for (final s in _uploadedSources) ...s.emails.map((e) => e.toLowerCase()),
      };
      final manualEmails = append
          ? _pdfEmails.where((e) => !sourceEmailSet.contains(e.toLowerCase())).toSet()
          : <String>{};

      if (!append) _uploadedSources.clear();

      final newlyExtracted = <String>[];
      int emptyFiles = 0;
      for (final file in result.files) {
        final extracted = await PdfParser.extractEmailsFromFile(
          name: file.name,
          bytes: file.bytes,
          path: file.path,
        );
        if (extracted.isEmpty) emptyFiles++;
        _uploadedSources.add((name: file.name, emails: extracted));
        newlyExtracted.addAll(extracted);
      }

      if (!mounted) return;
      setState(() {
        _rebuildPdfListFromSources(preserveManual: manualEmails);
        _showPdfEmails = _pdfEmails.isNotEmpty;
      });

      if (newlyExtracted.isNotEmpty) {
        await StorageService.saveContacts(newlyExtracted.toSet().toList(), source: 'PDF');
        _showMsg(
          'recipient',
          append
              ? 'Added ${newlyExtracted.toSet().length} email(s) — ${_pdfEmails.length} total.'
              : 'Extracted ${_pdfEmails.length} unique email(s) from ${result.files.length} file(s).',
          isError: false,
        );
      } else if (emptyFiles > 0) {
        _showMsg('recipient', 'No email addresses found in the selected file(s).');
      }
    } finally {
      if (mounted) setState(() => _isExtractingFiles = false);
    }
  }

  void _removeUploadedSource(int index) {
    if (index < 0 || index >= _uploadedSources.length) return;
    final removed = _uploadedSources[index].emails.map((e) => e.toLowerCase()).toSet();
    final oldSourceAll = {
      for (final s in _uploadedSources) ...s.emails.map((e) => e.toLowerCase()),
    };
    final manualEmails = _pdfEmails.where((e) => !oldSourceAll.contains(e.toLowerCase())).toSet();
    setState(() {
      _uploadedSources.removeAt(index);
      final remainingSourceEmails = {
        for (final s in _uploadedSources) ...s.emails.map((e) => e.toLowerCase()),
      };
      // Only keep manual emails; emails exclusive to the removed file are dropped.
      manualEmails.removeAll(removed.difference(remainingSourceEmails));
      _rebuildPdfListFromSources(preserveManual: manualEmails);
      _showPdfEmails = _pdfEmails.isNotEmpty;
    });
  }

  void _clearAllUploadedSources() {
    setState(() {
      _uploadedSources.clear();
      _rebuildPdfListFromSources();
      _showPdfEmails = false;
    });
  }

  IconData _fileTypeIcon(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    if (ext == 'pdf') return Icons.picture_as_pdf_rounded;
    if (ext == 'doc' || ext == 'docx') return Icons.description_rounded;
    if (const {'png', 'jpg', 'jpeg', 'webp', 'bmp', 'heic', 'gif'}.contains(ext)) {
      return Icons.image_rounded;
    }
    return Icons.insert_drive_file_rounded;
  }

  /// Syncs edited PDF email controllers back into [_pdfEmails], validating & deduplicating.
  bool _syncPdfEdits() {
    final next = <String>[];
    final seen = <String>{};
    for (final c in _pdfEmailControllers) {
      final e = c.text.trim().toLowerCase();
      if (e.isEmpty) continue;
      if (!_isValidEmail(e)) {
        _showMsg('recipient', 'Invalid email in PDF list: $e');
        return false;
      }
      if (seen.add(e)) next.add(e);
    }
    setState(() {
      _pdfEmails = next;
      _isPdfEmailEditing = false;
    });
    return true;
  }

  /// Adds one or more comma/space/newline-separated emails to [_pdfEmails] and saves them.
  Future<void> _addMorePdfEmails() async {
    final raw = _addPdfEmailController.text.trim();
    if (raw.isEmpty) return;
    if (_isPdfEmailEditing && !_syncPdfEdits()) return;

    final parts = raw.split(RegExp(r'[\s,;]+')).map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty);
    final existing = _pdfEmails.map((e) => e.toLowerCase()).toSet();
    final added = <String>[];
    final invalid = <String>[];

    for (final e in parts) {
      if (!_isValidEmail(e)) {
        invalid.add(e);
      } else if (existing.add(e)) {
        added.add(e);
      }
    }

    if (invalid.isNotEmpty) {
      _showMsg('recipient', 'Invalid email: ${invalid.first}');
      return;
    }
    if (added.isEmpty) {
      _addPdfEmailController.clear();
      _showMsg('recipient', 'Email already in list.', isError: false);
      return;
    }

    setState(() {
      _pdfEmails.addAll(added);
      for (final e in added) {
        _pdfEmailControllers.add(TextEditingController(text: e));
      }
      _showPdfEmails = true;
      _addPdfEmailController.clear();
    });
    await StorageService.saveContacts(added, source: 'PDF');
    _showMsg('recipient', 'Added ${added.length} email(s) to PDF list.', isError: false);
  }

  void _showMsg(String field, String msg, {bool isError = true}) {
    if (!mounted) return;
    setState(() {
      if (field == 'sender') { _senderMsg = msg; _isSenderErr = isError; }
      else if (field == 'recipient') { _recipientMsg = msg; _isRecipientErr = isError; }
      else if (field == 'date') { _dateMsg = msg; _isDateErr = isError; }
      else if (field == 'scheduleName') { _scheduleNameMsg = msg; _isScheduleNameErr = isError; }
      else if (field == 'subject') { _subjectMsg = msg; _isSubjectErr = isError; }
      else if (field == 'body') { _bodyMsg = msg; _isBodyErr = isError; }
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          if (field == 'sender' && _senderMsg == msg) _senderMsg = null;
          else if (field == 'recipient' && _recipientMsg == msg) _recipientMsg = null;
          else if (field == 'date' && _dateMsg == msg) _dateMsg = null;
          else if (field == 'scheduleName' && _scheduleNameMsg == msg) _scheduleNameMsg = null;
          else if (field == 'subject' && _subjectMsg == msg) _subjectMsg = null;
          else if (field == 'body' && _bodyMsg == msg) _bodyMsg = null;
        });
      }
    });
  }

  Widget _buildFieldMsg(String? msg, bool isError) {
    if (msg == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isError ? AppTheme.errorRed.withOpacity(0.1) : AppTheme.successGreen.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isError ? AppTheme.errorRed.withOpacity(0.3) : AppTheme.successGreen.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
              color: isError ? AppTheme.errorRed : AppTheme.successGreen, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(msg, style: TextStyle(color: isError ? AppTheme.errorRed : AppTheme.successGreen, fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13))),
        ],
      ),
    ).animate().fade().slideY(begin: -0.2, end: 0);
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
    final sender = _senderController.text.trim();
    if (!_isValidEmail(sender) || !_isAuthenticated) { _showMsg('sender', 'Authenticate a valid sender email first.'); return; }
    if (!_isStartedEditLocked && !DateHelpers.isFutureDmyTime(_dateController.text, _timeController.text, _isAm)) { _showMsg('date', 'Enter a valid future date and time.'); return; }

    final selectedDate = _dateController.text.trim().isEmpty
        ? DateHelpers.todayDmy()
        : _dateController.text.trim();
    if (!_isStartedEditLocked && _sendType != 'Single' && DateHelpers.isWeekendDmy(selectedDate)) {
      _showMsg('date', 'Multiple & PDF schedules cannot be made on Saturday or Sunday. Pick a weekday or use Single.');
      return;
    }
    if (!_isStartedEditLocked && _currentSenderUsage >= 50) {
      if (selectedDate == DateHelpers.todayDmy()) {
        final tmr = DateTime.now().add(const Duration(days: 1));
        _dateController.text = DateHelpers.formatDmy(tmr);
        _showMsg('date', 'Daily 50/50 limit reached today — date moved to Tomorrow. Tap Save to confirm.');
      } else {
        _showMsg('date', 'Daily 50/50 quota already full for $sender on $selectedDate. Choose another date or sender.');
      }
      return;
    }

    List<String> recipients = [];
    final seenRecipients = <String>{};
    if (_sendType == 'PDF') {
      if (_isPdfEmailEditing && !_syncPdfEdits()) return;
      if (_pdfEmails.isEmpty) { _showMsg('recipient', 'No emails extracted from PDF.'); return; }
      for (final raw in _pdfEmails) {
        final norm = raw.trim().toLowerCase();
        if (norm.isNotEmpty && seenRecipients.add(norm)) recipients.add(norm);
      }
    } else if (_sendType == 'Single') {
      final e = _singleEmailController.text.trim().toLowerCase();
      if (e.isEmpty || !_isValidEmail(e)) {
        _showMsg('recipient', 'Please enter a valid recipient email address.');
        return;
      }
      recipients.add(e);
      final remainingForDate = (50 - _currentSenderUsage).clamp(0, 50);
      if (recipients.length > remainingForDate) {
        _showMsg('recipient', 'Only $remainingForDate of 50 slots remaining for $sender on $selectedDate.');
        return;
      }
    } else {
      for (var c in _emailControllers) {
        final e = c.text.trim().toLowerCase();
        if (e.isNotEmpty) {
          if (!_isValidEmail(e)) { _showMsg('recipient', 'Please enter a valid email address: $e'); return; }
          if (seenRecipients.add(e)) recipients.add(e);
        }
      }
      if (recipients.isEmpty) { _showMsg('recipient', 'Add at least one recipient.'); return; }
      if (_sendType == 'Multiple' && recipients.length > 50) {
        _showMultipleLimitPopup();
        return;
      }
      final remainingForDate = (50 - _currentSenderUsage).clamp(0, 50);
      if (recipients.length > remainingForDate) {
        _showMsg('recipient', 'Only $remainingForDate of 50 slots remaining for $sender on $selectedDate.');
        return;
      }
    }
    
    // Same-name schedules are allowed with a warning; matching drafts are cleaned up on submit.
    if (_sendType == 'Multiple' || _sendType == 'PDF') {
      if (_scheduleNameController.text.trim().isEmpty) { _showMsg('scheduleName', 'Please provide a schedule name.'); return; }
    }
    
    if ((_sendType == 'Multiple' || _sendType == 'PDF') && _isCustomDelay) {
      final parsed = int.tryParse(_customDelayController.text.trim());
      if (parsed == null || parsed < 1 || parsed > 120) {
        setState(() => _delayMsg = 'Enter a valid custom delay between 1 and 120 minutes.');
        return;
      }
      _delayMinutes = parsed;
    }

    if (_sendType == 'PDF') {
      final inputLimit = int.tryParse(_dailyLimitController.text.trim()) ?? 0;
      if (inputLimit < 1 || inputLimit > 50) {
        setState(() {
          _dailyLimitMsg = inputLimit < 1 ? 'Enter at least 1 email per day.' : 'Max limit is 50.';
          _isDailyLimitErr = true;
        });
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) setState(() { _dailyLimitMsg = null; _isDailyLimitErr = false; });
        });
        return;
      }
    }
    
    if (!_useSavedFormat) {
      if (_subjectController.text.trim().isEmpty) { _showMsg('subject', 'Subject cannot be empty.'); return; }
      if (_bodyController.text.trim().isEmpty) { _showMsg('body', 'Body cannot be empty.'); return; }
      if (!RegExp(r'<[a-zA-Z][^>]*>').hasMatch(_bodyController.text)) { _showMsg('body', 'Body must contain HTML tags (e.g. <p>, <b>, <br>).'); return; }
    } else {
      if (_selectedSubject == null) { _showMsg('subject', 'Please select a saved subject.'); return; }
      if (_selectedBody == null) { _showMsg('body', 'Please select a saved body.'); return; }
    }
    unawaited(StorageService.saveContacts(recipients, source: _sendType, dateDmy: selectedDate));

    final dailyLimit = _sendType == 'PDF' ? (int.tryParse(_dailyLimitController.text.trim()) ?? 40) : 0;
    final newEmail = ScheduledEmail(
      id: (widget.editEmail != null && !widget.isDraft)
          ? widget.editEmail!.id
          : DateTime.now().millisecondsSinceEpoch.toString(),
      senderEmail: sender,
      type: _sendType,
      recipients: recipients,
      subject: _useSavedFormat ? (_selectedSubject?.content ?? '') : _subjectController.text,
      body: _useSavedFormat ? (_selectedBody?.content ?? '') : _bodyController.text,
      scheduledDate: _dateController.text,
      scheduledTime: '${_timeController.text} ${_isAm ? "AM" : "PM"}',
      scheduleName: _scheduleNameController.text.trim(),
      pdfName: _sendType == 'PDF' ? _pdfPath : null,
      dailyLimit: dailyLimit,
      sentCount: widget.editEmail?.sentCount ?? 0,
      lastSentDate: widget.editEmail?.lastSentDate,
      delayMinutes: _delayMinutes,
      forceWeekend: _sendType == 'Single',
      createdAt: widget.editEmail?.createdAt ?? DateHelpers.todayDmy(),
      subjectTemplateName: _useSavedFormat ? _selectedSubject?.name : null,
      bodyTemplateName: _useSavedFormat ? _selectedBody?.name : null,
    );

    // â”€â”€ PDF Conflict check for future dates â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
    if (_sendType == 'PDF' && widget.editEmail == null) {
      final conflict = await _checkPdfConflict(newEmail);
      if (conflict != null && mounted) {
        // Show resolution dialog — it will handle saving
        _showConflictDialog(newEmail, conflict);
        return;
      }
      final remainingOnStart = (50 - _currentSenderUsage).clamp(0, dailyLimit);
      if ((recipients.length > dailyLimit || recipients.length > remainingOnStart) && mounted) {
        final confirmed = await showMultiDayPlanDialog(
          context,
          email: newEmail,
          reservedByDate: _reservedByDate,
          isConfirmation: true,
        );
        if (confirmed != true) return;
      }
    }

    try {
      String? submitError;
      final ok = await VideoProgressDialog.show(
        context: context,
        assetPath: 'assets/scheduling_loader.mp4',
        preloadedController: _scheduleVideoCtrl,
        title: 'Creating Your Schedule...',
        subtitle: 'Preparing recipients & syncing cloud dispatch.\nYou can minimize the app safely — it finishes in the background.',
        task: () async {
          if (widget.editEmail != null && !widget.isDraft && widget.editEmail!.status == 'Paused') {
            await BackendService.updatePausedCampaign(newEmail);
          } else {
            if (widget.editEmail != null && !widget.isDraft) {
              await BackendService.deleteCampaign(widget.editEmail!.id);
            }
            await BackendService.createCampaign(newEmail);
          }
          _savedOrSubmitted = true;
          await _clearSubmittedDrafts(newEmail.scheduleName ?? '');
        },
        onError: (e) => submitError = e.toString().replaceFirst('Exception: ', ''),
      );
      if (ok == true) {
        if (mounted) Navigator.pop(context, true);
      } else if (submitError != null) {
        _showMsg('date', _cleanUserError(submitError!));
      }
    } catch (e) {
      _showMsg('date', 'Backend error: $e');
    } finally {
      if (mounted && !_savedOrSubmitted) setState(() => _isSubmitting = false);
    }
    } catch (e) {
      _showMsg('date', 'Failed to create schedule: $e');
    } finally {
      if (mounted && !_savedOrSubmitted) setState(() => _isSubmitting = false);
    }
  }

  // Returns the conflicting PDF schedule in O(N) via interval overlap.
  Future<ScheduledEmail?> _checkPdfConflict(ScheduledEmail newPdf) async {
    final allEmails = await BackendService.fetchCampaigns();
    final startDate = DateHelpers.parseDmy(newPdf.scheduledDate);
    if (startDate == null) return null;
    final dailyLimit = newPdf.dailyLimit > 0 ? newPdf.dailyLimit : 40;
    final totalDays = (newPdf.recipients.length / dailyLimit).ceil();
    if (totalDays <= 1) return null;

    final newStart = DateTime(startDate.year, startDate.month, startDate.day + 1);
    final newEnd = DateTime(startDate.year, startDate.month, startDate.day + totalDays - 1);

    for (final e in allEmails) {
      if (e.senderEmail != newPdf.senderEmail) continue;
      if (e.status == 'Success' || e.status == 'Failed' || e.status == 'Paused') continue;
      if (e.type != 'PDF' && e.type != 'Merged') continue;
      if (e.id == newPdf.id) continue;

      final eStart = DateHelpers.parseDmy(e.scheduledDate);
      if (eStart == null) continue;
      final eDailyLimit = e.dailyLimit > 0 ? e.dailyLimit : 40;
      final eTotalDays = (e.recipients.length / eDailyLimit).ceil();
      final normStart = DateTime(eStart.year, eStart.month, eStart.day);
      final normEnd = DateTime(eStart.year, eStart.month, eStart.day + eTotalDays - 1);

      if (!newStart.isAfter(normEnd) && !newEnd.isBefore(normStart)) {
        return e;
      }
    }
    return null;
  }

  void _showConflictDialog(ScheduledEmail newPdf, ScheduledEmail conflictingPdf) {
    final conflictName = conflictingPdf.scheduleName?.isNotEmpty == true
        ? conflictingPdf.scheduleName!
        : conflictingPdf.subject.isNotEmpty ? conflictingPdf.subject : 'Existing PDF';
    final newName = newPdf.scheduleName?.isNotEmpty == true
        ? newPdf.scheduleName!
        : 'New PDF';

    // Proportional daily merge allocation
    final remainingA = conflictingPdf.recipients.length - conflictingPdf.sentCount;
    final remainingB = newPdf.recipients.length;
    final total = remainingA + remainingB;
    final dailyLimit = newPdf.dailyLimit > 0 ? newPdf.dailyLimit : 40;
    final allocA = total > 0 ? (dailyLimit * remainingA / total).floor() : dailyLimit ~/ 2;
    final allocB = dailyLimit - allocA;

    // Queue: new PDF starts after existing PDF finishes
    final eStart = DateHelpers.parseDmy(conflictingPdf.scheduledDate);
    final eDailyLimit = conflictingPdf.dailyLimit > 0 ? conflictingPdf.dailyLimit : 40;
    final eTotalDays = eStart != null ? ((conflictingPdf.recipients.length - conflictingPdf.sentCount) / eDailyLimit).ceil() : 0;
    final queueStartDate = eStart?.add(Duration(days: eTotalDays));
    final queueDateStr = queueStartDate != null
        ? '${queueStartDate.day.toString().padLeft(2,'0')}/${queueStartDate.month.toString().padLeft(2,'0')}/${queueStartDate.year}'
        : 'After completion';

    showBlurredDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: Colors.white,
        title: Row(
          children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(color: AppTheme.warningAmber.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.warning_amber_rounded, color: AppTheme.warningAmber, size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Schedule Conflict', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 18, color: AppTheme.textDark)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppTheme.errorRed.withOpacity(0.06), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.errorRed.withOpacity(0.2))),
              child: Text(
                '"$conflictName" already occupies future dates for ${newPdf.senderEmail}. How would you like to handle "$newName"?',
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textDark),
              ),
            ),
            const SizedBox(height: 16),
            // Option 1: Queue After
            _ConflictOption(
              icon: Icons.schedule_rounded,
              color: AppTheme.primaryBlue,
              title: 'Queue After',
              subtitle: '"$newName" will start on $queueDateStr\nafter "$conflictName" finishes.',
              onTap: () async {
                Navigator.pop(ctx);
                final queued = newPdf.copyWith(queuedAfter: conflictingPdf.id, scheduledDate: queueDateStr);
                await BackendService.createCampaign(queued);
                _savedOrSubmitted = true;
                await _clearSubmittedDrafts(queued.scheduleName ?? '');
                if (mounted) Navigator.pop(context);
              },
            ),
            const SizedBox(height: 10),
            // Option 2: Merge
            _ConflictOption(
              icon: Icons.merge_rounded,
              color: AppTheme.successGreen,
              title: 'Merge PDFs',
              subtitle: 'Send together: $allocA/day from "$conflictName"\n+ $allocB/day from "$newName" (proportional split)',
              onTap: () async {
                Navigator.pop(ctx);
                await _saveMergedSchedule(newPdf, conflictingPdf, allocA, allocB);
                _savedOrSubmitted = true;
                await _clearSubmittedDrafts(newPdf.scheduleName ?? '');
                if (mounted) Navigator.pop(context);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(fontFamily: 'Inter', color: AppTheme.textMid)),
          ),
        ],
      ),
    );
  }

  Future<void> _saveMergedSchedule(
    ScheduledEmail newPdf,
    ScheduledEmail existingPdf,
    int allocExisting,
    int allocNew,
  ) async {
    final existingName = existingPdf.scheduleName?.isNotEmpty == true
        ? existingPdf.scheduleName!
        : existingPdf.subject.isNotEmpty ? existingPdf.subject : 'PDF-A';
    final newName = newPdf.scheduleName?.isNotEmpty == true
        ? newPdf.scheduleName!
        : 'PDF-B';

    final dailyLimit = (newPdf.dailyLimit > 0 ? newPdf.dailyLimit : 40);

    // Interleave recipients: existing remaining first, then new
    final existingRemaining = existingPdf.recipients.skip(existingPdf.sentCount).toList();
    final allRecipients = [...existingRemaining, ...newPdf.recipients];

    final mergedId = 'merged_${DateTime.now().millisecondsSinceEpoch}';
    final merged = ScheduledEmail(
      id: mergedId,
      senderEmail: newPdf.senderEmail,
      type: 'PDF',
      recipients: allRecipients,
      subject: newPdf.subject,
      body: newPdf.body,
      scheduledDate: existingPdf.scheduledDate, // start from existing PDF's date
      scheduledTime: existingPdf.scheduledTime,
      scheduleName: 'Merge: $existingName + $newName',
      pdfName: existingPdf.pdfName ?? existingPdf.scheduleName ?? 'Merged PDF',
      dailyLimit: dailyLimit,
      sentCount: 0,
      lastSentDate: existingPdf.lastSentDate,
      delayMinutes: newPdf.delayMinutes,
      // testing: weekend sending enabled until user asks to restore weekday-only
      forceWeekend: true,
      isMerged: true,
      mergedSourceIds: [existingPdf.id, newPdf.id],
      mergeContributions: {existingPdf.id: allocExisting, newPdf.id: allocNew},
      mergeSourceNames: {existingPdf.id: existingName, newPdf.id: newName},
    );

    await BackendService.deleteCampaign(existingPdf.id);
    await BackendService.createCampaign(merged);
  }

  Future<void> _clearSubmittedDrafts(String scheduleName) async {
    final idsToDelete = <String>{_draftId};
    if (widget.isDraft && widget.editEmail != null) {
      idsToDelete.add(widget.editEmail!.id);
    }
    final normalized = scheduleName.trim().toLowerCase();
    if (normalized.isNotEmpty) {
      for (final d in widget.existingDrafts) {
        if ((d.scheduleName?.trim().toLowerCase() ?? '') == normalized) {
          idsToDelete.add(d.id);
        }
      }
    }
    for (final id in idsToDelete) {
      await StorageService.deleteDraft(id);
    }
    widget.onDraftChanged?.call();
  }

  Future<void> _autoSaveDraftIfNeeded() async {
    if (_savedOrSubmitted) return;
    // Only auto-save for new schedules (once a name is typed) or when editing an existing draft.
    if (widget.editEmail != null && !widget.isDraft) return;
    final sender = _senderController.text.trim();
    final name = _scheduleNameController.text.trim();
    if (name.isEmpty || _isActiveScheduleNameConflict) return;
    final subject = _useSavedFormat
        ? (_selectedSubject?.content ?? '')
        : _subjectController.text;
    final body = _useSavedFormat
        ? (_selectedBody?.content ?? '')
        : _bodyController.text;
    final recipients = _sendType == 'PDF'
        ? _pdfEmails.toSet().toList()
        : (_sendType == 'Single'
            ? (_singleEmailController.text.trim().isNotEmpty ? [_singleEmailController.text.trim()] : <String>[])
            : _emailControllers
                .map((c) => c.text.trim())
                .where((e) => e.isNotEmpty)
                .toSet()
                .toList());

    final hasAnyContent = name.isNotEmpty ||
        sender.isNotEmpty ||
        recipients.isNotEmpty ||
        subject.trim().isNotEmpty ||
        body.trim().isNotEmpty ||
        _dateController.text.trim().isNotEmpty ||
        _timeController.text.trim().isNotEmpty;
    if (!hasAnyContent) return;

    final draft = ScheduledEmail(
      id: _draftId,
      senderEmail: sender,
      type: _sendType,
      recipients: recipients,
      subject: subject,
      body: body,
      scheduledDate: _dateController.text.trim(),
      scheduledTime: _timeController.text.trim().isNotEmpty
          ? '${_timeController.text.trim()} ${_isAm ? "AM" : "PM"}'
          : '',
      status: 'Draft',
      scheduleName: name,
      pdfName: _sendType == 'PDF' ? _pdfPath : null,
      dailyLimit: int.tryParse(_dailyLimitController.text.trim()) ?? 40,
      delayMinutes: _delayMinutes,
      forceWeekend: true,
      subjectTemplateName: _useSavedFormat ? _selectedSubject?.name : null,
      bodyTemplateName: _useSavedFormat ? _selectedBody?.name : null,
    );
    await StorageService.saveDraft(draft);
    widget.onDraftChanged?.call();
  }

  String _cleanUserError(Object e) {
    final raw = e.toString().replaceFirst('Exception: ', '').trim();
    final low = raw.toLowerCase();
    if (low.contains('socketexception') ||
        low.contains('clientexception') ||
        low.contains('failed host lookup') ||
        low.contains('timeout')) {
      return 'No internet connection or slow network. Please check your connection and try again.';
    }
    return raw.isEmpty ? 'Unable to complete request. Please try again.' : raw;
  }

  void _showMultipleLimitPopup() {
    FocusManager.instance.primaryFocus?.unfocus();
    showBlurredDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardBg(ctx),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: AppTheme.border(ctx)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.warningAmber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.info_outline_rounded, color: AppTheme.warningAmber, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '50 Email Daily Limit',
                style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 17, color: AppTheme.textPrimary(ctx)),
              ),
            ),
          ],
        ),
        content: Text(
          'Multiple mode supports up to 50 unique recipients for a single day.\n\nTo send to more than 50 recipients or across multiple days, please upload a PDF, Word, or image file.',
          style: TextStyle(fontFamily: 'Inter', fontSize: 13.5, height: 1.45, color: AppTheme.textSecondary(ctx)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Stay Here'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              if (mounted) setState(() => _sendType = 'PDF');
            },
            icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
            label: const Text('Switch to PDF'),
          ),
        ],
      ),
    );
  }

  void _appendMultipleRecipientField({bool focusNew = true}) {
    if (_emailControllers.length >= 50) {
      _showMultipleLimitPopup();
      return;
    }
    final ctrl = TextEditingController();
    final node = FocusNode();
    setState(() {
      _emailControllers.add(ctrl);
      _emailFocusNodes.add(node);
    });
    if (focusNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && node.canRequestFocus) node.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_savedOrSubmitted && (widget.isDraft || widget.editEmail == null)) {
          unawaited(_autoSaveDraftIfNeeded());
        }
      },
      child: RepaintBoundary(
        child: GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      behavior: HitTestBehavior.opaque,
      child: Container(
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Scrollable content
          Flexible(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title
                  Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: widget.editEmail != null
                              ? Text(
                                  'Edit Schedule',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary(context),
                                  ),
                                )
                              : (() {
                                  final d = DateHelpers.todayDmy();
                                  final wd = DateHelpers.weekdayName(d);
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'New Schedule',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary(context),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primaryBlue.withValues(alpha: 0.10),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.24)),
                                        ),
                                        child: Text(
                                          '$d ($wd)',
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                })(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Container(
                          width: 32, height: 32,
                          decoration: BoxDecoration(color: AppTheme.surfaceBg(context), borderRadius: BorderRadius.circular(8)),
                          child: Icon(Icons.close, size: 18, color: AppTheme.textSecondary(context)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ── Section 1: Name ──────────────────────────────────
                  _SectionHeader(title: '1  Schedule Name', icon: Icons.label_outline),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _scheduleNameController,
                    enabled: !_isDraftNameLocked,
                    maxLength: 30,
                    maxLengthEnforcement: MaxLengthEnforcement.enforced,
                    decoration: InputDecoration(
                      hintText: 'My Weekly Update Blast',
                      prefixIcon: const Icon(Icons.label_outline, size: 18),
                      suffixIcon: _isDraftNameLocked
                          ? const Icon(Icons.lock_rounded, size: 18, color: AppTheme.textLight)
                          : (_scheduleNameController.text.trim().isNotEmpty
                              ? Icon(
                                  _isScheduleNameDuplicate ? Icons.error_outline_rounded : Icons.check_circle_rounded,
                                  size: 18,
                                  color: _isScheduleNameDuplicate ? AppTheme.errorRed : AppTheme.successGreen,
                                )
                              : null),
                    ),
                  ).animate().fade().slideY(),
                  if (_isDraftNameLocked)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_rounded, size: 13, color: AppTheme.textLight),
                          const SizedBox(width: 5),
                          Text(
                            widget.isDraft
                                ? 'Schedule name cannot be changed while editing a draft'
                                : 'Schedule name cannot be changed while editing',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: AppTheme.textSecondary(context),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (_scheduleNameController.text.trim().isNotEmpty && _scheduleNameMsg == null) ...[
                    Builder(builder: (context) {
                      final norm = _scheduleNameController.text.trim().toLowerCase();
                      final matchingDraft = _isScheduleNameDuplicate
                          ? widget.existingDrafts.where((d) =>
                              d.id != widget.editEmail?.id &&
                              (d.scheduleName?.trim().toLowerCase() ?? '') == norm).firstOrNull
                          : null;
                      return Padding(
                        padding: const EdgeInsets.only(top: 6, left: 4),
                        child: Row(
                          children: [
                            Icon(
                              _isScheduleNameDuplicate ? Icons.warning_amber_rounded : Icons.check_circle_rounded,
                              size: 14,
                              color: _isScheduleNameDuplicate ? AppTheme.warningAmber : AppTheme.successGreen,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                matchingDraft != null
                                    ? 'A draft named "${matchingDraft.scheduleName}" exists — saving will replace it'
                                    : (_isScheduleNameDuplicate
                                        ? 'Name already exists — you can still proceed'
                                        : 'Unique schedule name available'),
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: _isScheduleNameDuplicate ? AppTheme.warningAmber : AppTheme.successGreen,
                                ),
                              ),
                            ),
                            if (matchingDraft != null && widget.onOpenDraft != null)
                              TextButton.icon(
                                onPressed: () {
                                  _savedOrSubmitted = true;
                                  Navigator.pop(context);
                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                    widget.onOpenDraft?.call(matchingDraft);
                                  });
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.open_in_new_rounded, size: 13, color: AppTheme.primaryBlue),
                                label: const Text(
                                  'Open Draft',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.primaryBlue,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }),
                  ],
                  _buildFieldMsg(_scheduleNameMsg, _isScheduleNameErr),
                  if (!_isNewScheduleNameReady)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, left: 4),
                      child: Row(
                        children: [
                          Icon(
                            _isActiveScheduleNameConflict ? Icons.error_outline_rounded : Icons.lock_outline_rounded,
                            size: 14,
                            color: _isActiveScheduleNameConflict ? AppTheme.errorRed : AppTheme.warningAmber,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _isActiveScheduleNameConflict
                                  ? 'This schedule name already exists — enter a unique name to unlock fields.'
                                  : 'Enter a unique schedule name first to unlock the rest of the form.',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: _isActiveScheduleNameConflict ? AppTheme.errorRed : AppTheme.warningAmber,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 24),

                  IgnorePointer(
                    ignoring: !_isNewScheduleNameReady,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: _isNewScheduleNameReady ? 1.0 : 0.42,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                  // â”€â”€ Section 2: Sender â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
                  _SectionHeader(title: '2  Sender Account', icon: Icons.account_circle_rounded),
                  const SizedBox(height: 10),
                  Autocomplete<String>(
                    optionsBuilder: (v) => (_isAuthenticated || v.text.isEmpty || _isValidEmail(v.text))
                        ? const Iterable<String>.empty()
                        : _suggestedSenders.where((s) => s.toLowerCase().contains(v.text.toLowerCase())),
                    onSelected: (s) => setState(() => _senderController.text = s),
                    optionsViewBuilder: (BuildContext ctx2, AutocompleteOnSelected<String> onSelected, Iterable<String> options) {
                      return Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          color: Colors.transparent,
                          child: Container(
                            width: min(MediaQuery.of(ctx2).size.width - 40, 560),
                            constraints: const BoxConstraints(maxHeight: 220),
                            margin: const EdgeInsets.only(top: 4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(color: AppTheme.primaryBlue.withOpacity(0.15), blurRadius: 20, offset: const Offset(0, 8)),
                                BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 6, offset: const Offset(0, 2)),
                              ],
                              border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.2)),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: ListView.separated(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                shrinkWrap: true,
                                itemCount: options.length,
                                separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEEEF5)),
                                itemBuilder: (BuildContext ctx3, int index) {
                                  final String option = options.elementAt(index);
                                  return InkWell(
                                    onTap: () => onSelected(option),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 32, height: 32,
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [AppTheme.primaryBlue, AppTheme.primaryBlue.withOpacity(0.7)],
                                                begin: Alignment.topLeft, end: Alignment.bottomRight,
                                              ),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Center(
                                              child: Text(
                                                option.isNotEmpty ? option[0].toUpperCase() : '?',
                                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              option,
                                              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppTheme.textDark, fontWeight: FontWeight.w500),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const Icon(Icons.north_west_rounded, size: 14, color: AppTheme.textLight),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ).animate().fade(duration: 200.ms).slideY(begin: -0.1, end: 0, duration: 200.ms, curve: Curves.easeOut),
                      );
                    },
                    fieldViewBuilder: (ctx, ctrl, focus, onSubmit) {
                      if (_senderController.text.isNotEmpty && ctrl.text.isEmpty) ctrl.text = _senderController.text;
                      final isSenderEditLocked = _isStartedEditLocked;
                      return TextField(
                        controller: ctrl,
                        focusNode: focus,
                        readOnly: _isAuthenticated || isSenderEditLocked,
                        onChanged: (v) => _senderController.text = v,
                        decoration: InputDecoration(
                          hintText: 'your@gmail.com',
                          prefixIcon: const Icon(Icons.alternate_email, size: 18),
                          suffixIcon: _isAuthenticated
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isSenderEditLocked ? Icons.lock_rounded : Icons.verified_rounded,
                                      color: isSenderEditLocked ? AppTheme.textLight : AppTheme.successGreen,
                                    ),
                                    if (!isSenderEditLocked)
                                      IconButton(
                                        tooltip: 'Switch sender',
                                        icon: const Icon(Icons.edit_outlined, size: 18),
                                        onPressed: () {
                                          setState(() {
                                            _isAuthenticated = false;
                                            _senderController.clear();
                                            ctrl.clear();
                                          });
                                          focus.requestFocus();
                                        },
                                      ),
                                  ],
                                )
                              : null,
                        ),
                      );
                    },
                  ),

                  if (!_isAuthenticated) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _isAuthenticating ? null : () => _authenticateWithGoogle(_senderController.text),
                        child: _isAuthenticating
                            ? const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 18, height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                  SizedBox(width: 10),
                                  Text('Authenticating...'),
                                ],
                              )
                            : const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.security_rounded, size: 18),
                                  SizedBox(width: 8),
                                  Text('Authenticate with Google'),
                                ],
                              ),
                      ),
                    ),
                  ],
                  _buildFieldMsg(_senderMsg, _isSenderErr),
                  if (_isAuthenticated && _isValidEmail(_senderController.text) && _dateController.text.length == 10) ...[
                    const SizedBox(height: 10),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: _dateQuotaFull
                            ? AppTheme.errorRed.withOpacity(0.08)
                            : (_currentSenderUsage >= 30
                                ? AppTheme.warningAmber.withOpacity(0.08)
                                : AppTheme.successGreen.withOpacity(0.08)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _dateQuotaFull
                              ? AppTheme.errorRed.withOpacity(0.4)
                              : (_currentSenderUsage >= 30
                                  ? AppTheme.warningAmber.withOpacity(0.4)
                                  : AppTheme.successGreen.withOpacity(0.4)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _dateQuotaFull
                                    ? Icons.block_rounded
                                    : (_currentSenderUsage >= 30
                                        ? Icons.warning_amber_rounded
                                        : Icons.check_circle_outline_rounded),
                                size: 15,
                                color: _dateQuotaFull
                                    ? AppTheme.errorRed
                                    : (_currentSenderUsage >= 30
                                        ? AppTheme.warningAmber
                                        : AppTheme.successGreen),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Builder(
                                  builder: (_) {
                                    final selDate = _dateController.text.trim().isEmpty
                                        ? DateHelpers.todayDmy()
                                        : _dateController.text.trim();
                                    final dateLabel = selDate == DateHelpers.todayDmy() ? 'Today' : selDate;
                                    return Text(
                                      _dateQuotaFull
                                          ? 'Quota FULL on $dateLabel (50 / 50)'
                                          : '$dateLabel: $_currentSenderUsage / 50 used',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _dateQuotaFull
                                            ? AppTheme.errorRed
                                            : (_currentSenderUsage >= 30
                                                ? AppTheme.warningAmber
                                                : AppTheme.successGreen),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          if (_dateQuotaFull) ...[
                            const SizedBox(height: 6),
                            const Text(
                              'This sender already has 50 emails sent or scheduled on this date. Pick another date or sender.',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                color: AppTheme.errorRed,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ] else ...[
                            const SizedBox(height: 4),
                            Builder(
                              builder: (_) {
                                final selDate = _dateController.text.trim().isEmpty
                                    ? DateHelpers.todayDmy()
                                    : _dateController.text.trim();
                                final rem = (50 - _currentSenderUsage).clamp(0, 50);
                                final dateWord = selDate == DateHelpers.todayDmy() ? 'today' : selDate;
                                return Text(
                                  '$rem emails remaining for $dateWord.',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11,
                                    color: _currentSenderUsage >= 30
                                        ? AppTheme.warningAmber
                                        : AppTheme.successGreen,
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ).animate().fade(duration: 250.ms),
                  ],
                  const SizedBox(height: 24),

                  // â”€â”€ Section 3: Recipients â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
                  _SectionHeader(title: '3  Recipients', icon: Icons.group_rounded),
                  const SizedBox(height: 10),
                  // Type selector (locked during edit so Single/Multiple/File cannot be switched)
                  Row(
                    children: ['Single', 'Multiple', 'File'].map((displayType) {
                      final type = displayType == 'File' ? 'PDF' : displayType;
                      final sel = _sendType == type;
                      final isEditLocked = widget.editEmail != null && !widget.isDraft;
                      return Expanded(
                        child: GestureDetector(
                          onTap: isEditLocked ? null : () => setState(() => _sendType = type),
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 200),
                            opacity: (isEditLocked && !sel) ? 0.42 : 1.0,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: sel ? AppTheme.primaryBlue : AppTheme.surfaceBg(context),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: sel ? AppTheme.primaryBlue : AppTheme.border(context),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    displayType,
                                    style: TextStyle(
                                      fontFamily: 'Inter', fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: sel ? Colors.white : AppTheme.textSecondary(context),
                                    ),
                                  ),
                                  if (isEditLocked && sel) ...[
                                    const SizedBox(width: 4),
                                    const Icon(Icons.lock_rounded, size: 12, color: Colors.white),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),

                  // Recipient inputs

                  if (_sendType == 'Single')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextField(
                        controller: _singleEmailController,
                        focusNode: _singleEmailFocusNode,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          hintText: 'Recipient email address',
                          prefixIcon: Icon(Icons.email_outlined, size: 18),
                        ),
                      ),
                    )
                  else if (_sendType == 'Multiple')
                    Builder(builder: (context) {
                      final lockedCount = _isStartedEditLocked
                          ? widget.editEmail!.sentCount.clamp(0, _emailControllers.length)
                          : 0;
                      while (_emailFocusNodes.length < _emailControllers.length) {
                        _emailFocusNodes.add(FocusNode());
                      }
                      final pendingCount = _emailControllers.length - lockedCount;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (int i = 0; i < lockedCount; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: TextField(
                                controller: _emailControllers[i],
                                focusNode: _emailFocusNodes[i],
                                readOnly: true,
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(Icons.check_circle_rounded, size: 18, color: AppTheme.successGreen),
                                  suffixIcon: Container(
                                    margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppTheme.successGreen.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      'Sent',
                                      style: TextStyle(fontFamily: 'Inter', fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.successGreen),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (pendingCount > 0)
                            ReorderableListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              buildDefaultDragHandles: false,
                              itemCount: pendingCount,
                              onReorderStart: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                              proxyDecorator: (child, index, animation) {
                                final i = lockedCount + index;
                                final text = i < _emailControllers.length ? _emailControllers[i].text.trim() : '';
                                return Align(
                                  alignment: Alignment.topCenter,
                                  child: Material(
                                    color: Colors.transparent,
                                    elevation: 0,
                                    child: Container(
                                      height: 50,
                                      padding: const EdgeInsets.symmetric(horizontal: 12),
                                      decoration: BoxDecoration(
                                        color: AppTheme.cardBg(context),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: AppTheme.primaryBlue, width: 1.5),
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppTheme.primaryBlue.withValues(alpha: 0.16),
                                            blurRadius: 10,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.drag_handle_rounded, size: 18, color: AppTheme.primaryBlue),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              text.isEmpty ? 'Recipient ${i + 1} email' : text,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 14,
                                                color: text.isEmpty ? AppTheme.textSecondary(context) : AppTheme.textPrimary(context),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                              onReorder: (oldLocal, newLocal) {
                                setState(() {
                                  if (newLocal > oldLocal) newLocal -= 1;
                                  final from = lockedCount + oldLocal;
                                  final to = lockedCount + newLocal;
                                  final ctrl = _emailControllers.removeAt(from);
                                  _emailControllers.insert(to, ctrl);
                                  if (from < _emailFocusNodes.length) {
                                    final fn = _emailFocusNodes.removeAt(from);
                                    _emailFocusNodes.insert(to.clamp(0, _emailFocusNodes.length), fn);
                                  }
                                });
                              },
                              itemBuilder: (ctx, localIdx) {
                                final i = lockedCount + localIdx;
                                final ctrl = _emailControllers[i];
                                return Padding(
                                  key: ObjectKey(ctrl),
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: TextField(
                                    controller: ctrl,
                                    focusNode: _emailFocusNodes[i],
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    onSubmitted: (_) {
                                      if (i == _emailControllers.length - 1 && ctrl.text.trim().isNotEmpty) {
                                        if (_emailControllers.length >= 50) {
                                          _showMultipleLimitPopup();
                                        } else {
                                          _appendMultipleRecipientField(focusNew: true);
                                        }
                                      } else if (i + 1 < _emailFocusNodes.length) {
                                        _emailFocusNodes[i + 1].requestFocus();
                                      }
                                    },
                                    onChanged: (val) {
                                      final prevLen = _multiPrevLengths[ctrl] ?? 0;
                                      _multiPrevLengths[ctrl] = val.length;
                                      // Only auto-split/append on paste — never steal focus while typing manually.
                                      final isPaste = (val.length - prevLen) > 2;
                                      if (!isPaste) return;
                                      if (RegExp(r'[,;\n\r]').hasMatch(val)) {
                                        final parts = val
                                            .split(RegExp(r'[,;\n\r]+'))
                                            .map((p) => p.trim())
                                            .where((p) => p.isNotEmpty)
                                            .toList();
                                        if (parts.isNotEmpty) {
                                          ctrl.text = parts.first;
                                          ctrl.selection = TextSelection.collapsed(offset: parts.first.length);
                                          _multiPrevLengths[ctrl] = parts.first.length;
                                          setState(() {
                                            for (final extra in parts.skip(1)) {
                                              if (_emailControllers.length >= 50) break;
                                              final nc = TextEditingController(text: extra);
                                              _multiPrevLengths[nc] = extra.length;
                                              _emailControllers.insert(i + 1, nc);
                                              _emailFocusNodes.insert(i + 1, FocusNode());
                                            }
                                          });
                                          if (_emailControllers.length >= 50) {
                                            _showMultipleLimitPopup();
                                          } else if (_emailControllers.last.text.trim().isNotEmpty) {
                                            _appendMultipleRecipientField(focusNew: true);
                                          }
                                        }
                                      } else if (i == _emailControllers.length - 1 && _isValidEmail(val.trim())) {
                                        if (_emailControllers.length >= 50) {
                                          _showMultipleLimitPopup();
                                        } else {
                                          _appendMultipleRecipientField(focusNew: true);
                                        }
                                      }
                                    },
                                    decoration: InputDecoration(
                                      hintText: 'Recipient ${i + 1} email',
                                      prefixIcon: ReorderableDragStartListener(
                                        index: localIdx,
                                        child: const MouseRegion(
                                          cursor: SystemMouseCursors.grab,
                                          child: Padding(
                                            padding: EdgeInsets.all(12),
                                            child: Icon(Icons.drag_handle_rounded, size: 18, color: AppTheme.textLight),
                                          ),
                                        ),
                                      ),
                                      suffixIcon: _emailControllers.length - lockedCount > 1
                                          ? IconButton(
                                              icon: const Icon(Icons.remove_circle_outline, color: AppTheme.errorRed, size: 18),
                                              onPressed: () {
                                                setState(() {
                                                  final removed = _emailControllers.removeAt(i);
                                                  _multiPrevLengths.remove(removed);
                                                  removed.dispose();
                                                  if (i < _emailFocusNodes.length) {
                                                    _emailFocusNodes.removeAt(i).dispose();
                                                  }
                                                });
                                              },
                                            )
                                          : null,
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      );
                    }),

                  if (_sendType == 'Multiple')
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () => _appendMultipleRecipientField(focusNew: true),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add Recipient'),
                        ),
                        const Spacer(),
                        Text(
                          '${_emailControllers.where((c) => c.text.trim().isNotEmpty).length} / 50 max',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _emailControllers.length >= 50
                                ? AppTheme.warningAmber
                                : AppTheme.textSecondary(context),
                          ),
                        ),
                      ],
                    ),

                  if (_sendType == 'PDF') ...[
                    Builder(builder: (_) {
                      final canEditFiles = !(widget.editEmail != null && !widget.isDraft);
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceBg(context),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _uploadedSources.isNotEmpty ? AppTheme.primaryBlue : AppTheme.border(context),
                            width: _uploadedSources.isNotEmpty ? 1.5 : 1,
                          ),
                        ),
                        child: _uploadedSources.isEmpty
                            ? InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: canEditFiles && !_isExtractingFiles ? () => _pickFiles(append: false) : null,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Column(
                                    children: [
                                      if (_isExtractingFiles)
                                        const SizedBox(
                                          width: 34,
                                          height: 34,
                                          child: CircularProgressIndicator(strokeWidth: 2.5),
                                        )
                                      else
                                        Icon(
                                          Icons.upload_file_rounded,
                                          size: 40,
                                          color: AppTheme.textSecondary(context),
                                        ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _isExtractingFiles
                                            ? 'Extracting emails...'
                                            : 'Tap to upload PDF, CSV, TXT, Word, or Image',
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.textPrimary(context),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Supports .pdf, .csv, .txt, .docx, .doc, .png, .jpg (multi-file)',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 11,
                                          color: AppTheme.textSecondary(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.folder_copy_rounded, size: 18, color: AppTheme.primaryBlue),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${_uploadedSources.length} file${_uploadedSources.length == 1 ? '' : 's'} • ${_pdfEmails.length} unique email${_pdfEmails.length == 1 ? '' : 's'}',
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textPrimary(context),
                                          ),
                                        ),
                                      ),
                                      if (_isExtractingFiles)
                                        const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  for (int i = 0; i < _uploadedSources.length; i++)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: AppTheme.cardBg(context),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: AppTheme.border(context)),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(_fileTypeIcon(_uploadedSources[i].name), size: 18, color: AppTheme.primaryBlue),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                _uploadedSources[i].name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily: 'Inter',
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppTheme.textPrimary(context),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '${_uploadedSources[i].emails.length}',
                                              style: const TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: AppTheme.successGreen,
                                              ),
                                            ),
                                            if (canEditFiles) ...[
                                              const SizedBox(width: 6),
                                              InkWell(
                                                borderRadius: BorderRadius.circular(6),
                                                onTap: () => _removeUploadedSource(i),
                                                child: const Padding(
                                                  padding: EdgeInsets.all(2),
                                                  child: Icon(Icons.close_rounded, size: 16, color: AppTheme.errorRed),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  if (canEditFiles) ...[
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            onPressed: _isExtractingFiles ? null : () => _pickFiles(append: true),
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                            ),
                                            icon: const Icon(Icons.add_rounded, size: 16),
                                            label: const Text('Add File', style: TextStyle(fontSize: 12)),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            onPressed: _isExtractingFiles ? null : () => _pickFiles(append: false),
                                            style: OutlinedButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                            ),
                                            icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                                            label: const Text('Replace', style: TextStyle(fontSize: 12)),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        OutlinedButton.icon(
                                          onPressed: _isExtractingFiles ? null : _clearAllUploadedSources,
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: AppTheme.errorRed,
                                            side: BorderSide(color: AppTheme.errorRed.withValues(alpha: 0.4)),
                                            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                          ),
                                          icon: const Icon(Icons.delete_outline_rounded, size: 16),
                                          label: const Text('Remove', style: TextStyle(fontSize: 12)),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                      ).animate().fade().scale();
                    }),
                    const SizedBox(height: 10),
                    // Add extra email(s) only after at least one file has been uploaded.
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _addPdfEmailController,
                            enabled: _uploadedSources.isNotEmpty,
                            keyboardType: TextInputType.emailAddress,
                            onSubmitted: (_) {
                              if (_uploadedSources.isNotEmpty) _addMorePdfEmails();
                            },
                            decoration: InputDecoration(
                              hintText: _uploadedSources.isNotEmpty
                                  ? 'Add email(s) to File list (comma separated)'
                                  : 'Upload a file first to enable adding emails',
                              prefixIcon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: _uploadedSources.isNotEmpty ? _addMorePdfEmails : null,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add'),
                        ),
                      ],
                    ),
                    // PDF Emails panel
                    if (_pdfEmails.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: () => setState(() => _showPdfEmails = !_showPdfEmails),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppTheme.successGreen.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.successGreen.withOpacity(0.32)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.list_alt_rounded, size: 18, color: AppTheme.successGreen),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${_pdfEmails.length} emails in PDF list — tap to ${_showPdfEmails ? 'hide' : 'review, add or edit'}',
                                  style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.successGreen),
                                ),
                              ),
                              Icon(_showPdfEmails ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: AppTheme.successGreen),
                            ],
                          ),
                        ),
                      ),
                      if (_showPdfEmails) ...[
                        const SizedBox(height: 8),
                        Container(
                          height: 260,
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppTheme.border(context)),
                            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2))],
                          ),
                          child: _isPdfEmailEditing
                              ? ListView.separated(
                                  padding: const EdgeInsets.all(8),
                                  physics: const BouncingScrollPhysics(),
                                  itemCount: _pdfEmailControllers.length,
                                  separatorBuilder: (_, __) => Divider(height: 1, color: AppTheme.border(context)),
                                  itemBuilder: (ctx, idx) {
                                    final isLocked = _isStartedEditLocked && idx < widget.editEmail!.sentCount;
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                                      child: Row(
                                        children: [
                                          Text('${idx + 1}.', style: TextStyle(fontFamily: 'Inter', fontSize: 11, color: AppTheme.textSecondary(context), fontWeight: FontWeight.w600)),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: TextField(
                                              controller: _pdfEmailControllers[idx],
                                              readOnly: isLocked,
                                              style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textPrimary(context)),
                                              decoration: const InputDecoration(
                                                isDense: true,
                                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                              ),
                                            ),
                                          ),
                                          if (!isLocked)
                                            IconButton(
                                              icon: const Icon(Icons.remove_circle_outline, color: AppTheme.errorRed, size: 18),
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(),
                                              onPressed: () {
                                                final removed = _pdfEmailControllers.removeAt(idx);
                                                removed.dispose();
                                                setState(() => _pdfEmails.removeAt(idx));
                                              },
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                )
                              : Builder(builder: (ctx) {
                                  final lockedCount = _isStartedEditLocked
                                      ? widget.editEmail!.sentCount.clamp(0, _pdfEmails.length)
                                      : 0;
                                  final pendingCount = _pdfEmails.length - lockedCount;
                                  return SingleChildScrollView(
                                    padding: const EdgeInsets.all(8),
                                    physics: const BouncingScrollPhysics(),
                                    child: Column(
                                      children: [
                                        for (int idx = 0; idx < lockedCount; idx++)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 22, height: 22,
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.successGreen.withValues(alpha: 0.14),
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: const Center(
                                                    child: Icon(Icons.check_rounded, size: 13, color: AppTheme.successGreen),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(child: Text(_pdfEmails[idx], style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textSecondary(context)))),
                                                const Text('Sent', style: TextStyle(fontFamily: 'Inter', fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.successGreen)),
                                              ],
                                            ),
                                          ),
                                        if (pendingCount > 0)
                                          ReorderableListView.builder(
                                            shrinkWrap: true,
                                            physics: const NeverScrollableScrollPhysics(),
                                            buildDefaultDragHandles: false,
                                            itemCount: pendingCount,
                                            onReorderStart: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                                            proxyDecorator: (child, index, animation) {
                                              final idx = lockedCount + index;
                                              final addr = idx < _pdfEmails.length ? _pdfEmails[idx] : '';
                                              return Material(
                                                color: Colors.transparent,
                                                elevation: 0,
                                                child: Container(
                                                  height: 40,
                                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.cardBg(context),
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(color: AppTheme.primaryBlue, width: 1.5),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: AppTheme.primaryBlue.withValues(alpha: 0.16),
                                                        blurRadius: 10,
                                                        offset: const Offset(0, 3),
                                                      ),
                                                    ],
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      const Icon(Icons.drag_handle_rounded, size: 17, color: AppTheme.primaryBlue),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: Text(
                                                          addr,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(
                                                            fontFamily: 'Inter',
                                                            fontSize: 13,
                                                            color: AppTheme.textPrimary(context),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                            onReorder: (oldLocal, newLocal) {
                                              setState(() {
                                                if (newLocal > oldLocal) newLocal -= 1;
                                                final from = lockedCount + oldLocal;
                                                final to = lockedCount + newLocal;
                                                final email = _pdfEmails.removeAt(from);
                                                _pdfEmails.insert(to, email);
                                                if (from < _pdfEmailControllers.length) {
                                                  final ctrl = _pdfEmailControllers.removeAt(from);
                                                  _pdfEmailControllers.insert(to.clamp(0, _pdfEmailControllers.length), ctrl);
                                                }
                                              });
                                            },
                                            itemBuilder: (_, localIdx) {
                                              final idx = lockedCount + localIdx;
                                              final addr = _pdfEmails[idx];
                                              return ReorderableDelayedDragStartListener(
                                                key: ValueKey('pdf_${idx}_$addr'),
                                                index: localIdx,
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                                  decoration: BoxDecoration(
                                                    border: Border(bottom: BorderSide(color: AppTheme.border(context), width: 0.6)),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      ReorderableDragStartListener(
                                                        index: localIdx,
                                                        child: const Icon(Icons.drag_handle_rounded, size: 17, color: AppTheme.textLight),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Container(
                                                        width: 22, height: 22,
                                                        decoration: BoxDecoration(
                                                          color: AppTheme.primaryBlue.withOpacity(0.12),
                                                          shape: BoxShape.circle,
                                                        ),
                                                        child: Center(
                                                          child: Text('${idx + 1}', style: const TextStyle(fontFamily: 'Inter', fontSize: 10, color: AppTheme.primaryBlue, fontWeight: FontWeight.w700)),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(child: Text(addr, style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppTheme.textPrimary(context)))),
                                                      IconButton(
                                                        tooltip: 'Remove',
                                                        icon: const Icon(Icons.close_rounded, size: 16, color: AppTheme.errorRed),
                                                        padding: EdgeInsets.zero,
                                                        constraints: const BoxConstraints(),
                                                        onPressed: () {
                                                          if (idx < _pdfEmailControllers.length) {
                                                            _pdfEmailControllers.removeAt(idx).dispose();
                                                          }
                                                          setState(() => _pdfEmails.removeAt(idx));
                                                        },
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                      ],
                                    ),
                                  );
                                }),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (_isPdfEmailEditing)
                              TextButton.icon(
                                onPressed: _syncPdfEdits,
                                icon: const Icon(Icons.check_rounded, size: 16),
                                label: const Text('Save Edits'),
                              )
                            else
                              TextButton.icon(
                                onPressed: () {
                                  for (var c in _pdfEmailControllers) c.dispose();
                                  _pdfEmailControllers.clear();
                                  for (final e in _pdfEmails) _pdfEmailControllers.add(TextEditingController(text: e));
                                  setState(() => _isPdfEmailEditing = true);
                                },
                                icon: const Icon(Icons.edit_rounded, size: 16),
                                label: const Text('Edit Emails'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ],
                  _buildFieldMsg(_recipientMsg, _isRecipientErr),
                  if (_sendType == 'PDF') ...[
                    const SizedBox(height: 10),
                    Builder(builder: (_) {
                      final rawLimit = _dailyLimitController.text.trim();
                      final parsed = int.tryParse(rawLimit);
                      final invalidLimit = rawLimit.isEmpty || parsed == null || parsed < 1 || parsed > 50;
                      final chosen = (parsed ?? 40).clamp(1, 50);
                      final remStart = (50 - _currentSenderUsage).clamp(0, 50);
                      final helper = invalidLimit
                          ? null
                          : (_currentSenderUsage > 0 && remStart < chosen
                              ? '$remStart remaining on start day, then $chosen/day on next days (max 50/day).'
                              : 'Max 50/day. Campaign sends up to $chosen emails each day.');
                      return TextField(
                        controller: _dailyLimitController,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Emails per day',
                          hintText: '40',
                          prefixIcon: const Icon(Icons.speed_rounded, size: 18),
                          helperText: helper,
                          helperMaxLines: 2,
                          errorText: invalidLimit ? 'Enter between 1 and 50 emails per day (max 50).' : null,
                        ),
                      );
                    }),
                    _buildFieldMsg(_dailyLimitMsg, _isDailyLimitErr),
                  ],
                  // â”€â”€ Delay Between Emails (Anti-Spam) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
                  if (_sendType == 'Multiple' || _sendType == 'PDF') ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.15)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.timer_outlined, size: 16, color: AppTheme.primaryBlue),
                              const SizedBox(width: 6),
                              const Text(
                                'Delay Between Emails',
                                style: TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue),
                              ),
                              const Spacer(),
                              Text(
                                '$_delayMinutes min between each email',
                                style: const TextStyle(fontFamily: 'Inter', fontSize: 11, color: AppTheme.successGreen),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Slower sending = less chance of being blocked as spam',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 11, color: AppTheme.textLight),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              ...[2, 4, 6, 8].map((min) {
                                final selected = !_isCustomDelay && _delayMinutes == min;
                                return Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() {
                                      _isCustomDelay = false;
                                      _delayMinutes = min;
                                      _delayMsg = null;
                                    }),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 200),
                                      margin: const EdgeInsets.symmetric(horizontal: 2),
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      decoration: BoxDecoration(
                                        color: selected ? AppTheme.primaryBlue : AppTheme.surfaceBg(context),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: selected ? AppTheme.primaryBlue : AppTheme.border(context)),
                                      ),
                                      child: Center(
                                        child: Text(
                                          '${min}m',
                                          style: TextStyle(
                                            fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w700,
                                            color: selected ? Colors.white : AppTheme.textPrimary(context),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () => setState(() {
                                    _isCustomDelay = true;
                                    _customDelayController.clear();
                                    _delayMsg = null;
                                  }),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    margin: const EdgeInsets.symmetric(horizontal: 2),
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    decoration: BoxDecoration(
                                      color: _isCustomDelay ? AppTheme.primaryBlue : AppTheme.surfaceBg(context),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: _isCustomDelay ? AppTheme.primaryBlue : AppTheme.border(context)),
                                    ),
                                    child: Center(
                                      child: Text(
                                        'Custom',
                                        style: TextStyle(
                                          fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w700,
                                          color: _isCustomDelay ? Colors.white : AppTheme.textPrimary(context),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_isCustomDelay) ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _customDelayController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              onChanged: (val) {
                                final parsed = int.tryParse(val.trim());
                                setState(() {
                                  if (parsed != null && parsed >= 1 && parsed <= 120) {
                                    _delayMinutes = parsed;
                                    _delayMsg = null;
                                  } else if (val.trim().isNotEmpty) {
                                    _delayMsg = 'Enter minutes between 1 and 120';
                                  } else {
                                    _delayMsg = null;
                                  }
                                });
                              },
                              decoration: InputDecoration(
                                hintText: 'Enter delay in minutes (1–120)',
                                isDense: true,
                                prefixIcon: const Icon(Icons.edit_calendar_outlined, size: 17),
                                suffixText: 'min',
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                            if (_delayMsg != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6, left: 2),
                                child: Text(
                                  _delayMsg!,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.errorRed,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),

                  // â”€â”€ Section 4: Email content â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
                  _SectionHeader(title: '4  Email Content', icon: Icons.edit_note_rounded),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            Future.delayed(const Duration(milliseconds: 50), () {
                              if (mounted) setState(() { _useSavedFormat = false; });
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: !_useSavedFormat ? AppTheme.primaryBlue : AppTheme.bgSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: !_useSavedFormat ? AppTheme.primaryBlue : AppTheme.divider),
                            ),
                            child: Center(child: Text('Make New', style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: !_useSavedFormat ? Colors.white : AppTheme.textMid))),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            Future.delayed(const Duration(milliseconds: 50), () {
                              if (mounted) setState(() { _useSavedFormat = true; });
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _useSavedFormat ? AppTheme.primaryBlue : AppTheme.bgSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: _useSavedFormat ? AppTheme.primaryBlue : AppTheme.divider),
                            ),
                            child: Center(child: Text('Use Saved', style: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: _useSavedFormat ? Colors.white : AppTheme.textMid))),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (!_useSavedFormat) ...[
                    TextField(
                      controller: _subjectController,
                      minLines: 4,
                      maxLines: 8,
                      decoration: const InputDecoration(
                        hintText: 'Subject line',
                        prefixIcon: Icon(Icons.subject_rounded, size: 18),
                      ),
                    ),
                    _buildFieldMsg(_subjectMsg, _isSubjectErr),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Email Body (HTML)',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary(context),
                          ),
                        ),
                        CodePreviewToggle(
                          showPreview: _previewBody,
                          onChanged: (v) => setState(() => _previewBody = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      child: _previewBody
                          ? HtmlPreviewBox(
                              key: const ValueKey('sched_preview'),
                              htmlContent: _bodyController.text,
                              minHeight: 190,
                            )
                          : TextField(
                              key: const ValueKey('sched_code'),
                              controller: _bodyController,
                              minLines: 8,
                              maxLines: 15,
                              onChanged: (val) {
                                final pastedHtml = !_previewBody &&
                                    (val.length - _lastBodyLen > 20) &&
                                    RegExp(r'<[a-zA-Z][^>]*>').hasMatch(val);
                                _lastBodyLen = val.length;
                                if (pastedHtml) {
                                  setState(() => _previewBody = true);
                                }
                              },
                              decoration: const InputDecoration(
                                hintText: 'Write your HTML email body here... (e.g. <b>Hello</b>)',
                                alignLabelWithHint: true,
                                contentPadding: EdgeInsets.all(16),
                              ),
                            ),
                    ),
                    _buildFieldMsg(_bodyMsg, _isBodyErr),
                  ] else ...[
                    _AnimatedDropdownPicker(
                      icon: Icons.subject_rounded,
                      hint: 'Select Subject',
                      items: _savedSubjects,
                      selected: _selectedSubject,
                      onSelected: (v) => setState(() => _selectedSubject = v),
                    ),
                    _buildFieldMsg(_subjectMsg, _isSubjectErr),
                    const SizedBox(height: 10),
                    _AnimatedDropdownPicker(
                      icon: Icons.edit_note_rounded,
                      hint: 'Select Body',
                      items: _savedBodies,
                      selected: _selectedBody,
                      onSelected: (v) => setState(() => _selectedBody = v),
                    ),
                    _buildFieldMsg(_bodyMsg, _isBodyErr),
                  ],
                  const SizedBox(height: 24),

                  // â”€â”€ Section 5: Schedule time â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
                  _SectionHeader(title: '5  Schedule Date & Time', icon: Icons.schedule_rounded),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: IgnorePointer(
                          ignoring: _isStartedEditLocked,
                          child: Opacity(
                            opacity: _isStartedEditLocked ? 0.55 : 1.0,
                            child: _DateFieldWithQuickButtons(
                              controller: _dateController,
                              timeController: _timeController,
                              isAm: _isAm,
                              allowWeekend: _sendType == 'Single',
                              onTodayPicked: () {
                                if (DateTime.now().hour >= 12 && _isAm) {
                                  setState(() => _isAm = false);
                                }
                              },
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _timeController,
                                enabled: !_isStartedEditLocked,
                                keyboardType: TextInputType.number,
                                inputFormatters: [TimeInputFormatter()],
                                decoration: const InputDecoration(hintText: '12:00'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: _isStartedEditLocked
                                  ? null
                                  : () {
                                      setState(() => _isAm = !_isAm);
                                      _validateDateTimeRealtime();
                                    },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 17),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryBlue.withOpacity(_isStartedEditLocked ? 0.04 : 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.3)),
                                ),
                                child: Text(
                                  _isAm ? 'AM' : 'PM',
                                  style: TextStyle(
                                    color: _isStartedEditLocked ? AppTheme.textLight : AppTheme.primaryBlue,
                                    fontFamily: 'Inter',
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_isStartedEditLocked)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_rounded, size: 13, color: AppTheme.textLight),
                          const SizedBox(width: 5),
                          Text(
                            'Date, time, sender & name are locked after sending has started',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: AppTheme.textSecondary(context)),
                          ),
                        ],
                      ),
                    ),
                  _buildFieldMsg(_dateMsg, _isDateErr),
                  const SizedBox(height: 28),

                  // Submit
                  if (_currentSenderUsage >= 50 && _dateController.text.trim() == DateHelpers.todayDmy())
                    GestureDetector(
                      onTap: () {
                        final tmr = DateTime.now().add(const Duration(days: 1));
                        setState(() {
                          _dateController.text = DateHelpers.formatDmy(tmr);
                        });
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                        decoration: BoxDecoration(
                          color: AppTheme.errorRed.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.35)),
                        ),
                        child: const Center(
                          child: Text(
                            'Daily 50/50 limit reached today. Tap to move to Tomorrow.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppTheme.errorRed, fontFamily: 'Inter', fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        onPressed: (_isSubmitting ||
                                (_sendType == 'PDF' &&
                                    ((int.tryParse(_dailyLimitController.text.trim()) ?? 0) < 1 ||
                                        (int.tryParse(_dailyLimitController.text.trim()) ?? 0) > 50)))
                            ? null
                            : _submit,
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                              )
                            : Text(
                                widget.editEmail != null ? 'Update Schedule' : 'Save & Schedule',
                                style: const TextStyle(fontFamily: 'Outfit', fontSize: 17, fontWeight: FontWeight.w700),
                              ),
                      ),
                    ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ), // closes GestureDetector child: Container
      ), // closes GestureDetector
      ), // closes RepaintBoundary
    ); // closes PopScope
  }
}

class _DateFieldWithQuickButtons extends StatelessWidget {
  final TextEditingController controller;
  final TextEditingController? timeController;
  final bool? isAm;
  final bool allowWeekend;
  final VoidCallback? onTodayPicked;
  const _DateFieldWithQuickButtons({
    required this.controller,
    this.timeController,
    this.isAm,
    this.allowWeekend = true,
    this.onTodayPicked,
  });

  static String _formatDate(DateTime dt) => DateHelpers.formatDmy(dt);

  static String _shortDay(String full) => full.length >= 3 ? full.substring(0, 3) : full;

  DateTime _nextValidDay(DateTime start) {
    var d = DateTime(start.year, start.month, start.day);
    if (!allowWeekend) {
      while (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday) {
        d = d.add(const Duration(days: 1));
      }
    }
    return d;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
    final listenable = timeController != null
        ? Listenable.merge([controller, timeController!])
        : controller;
    return AnimatedBuilder(
      animation: listenable,
      builder: (context, _) {
        final trimmed = controller.text.trim();
        final weekdayStr = DateHelpers.weekdayName(trimmed);
        final now = DateTime.now();
        final todayStr = DateHelpers.todayDmy();
        final hasCompleteTime = timeController != null &&
            isAm != null &&
            RegExp(r'^\d{1,2}:\d{2}$').hasMatch(timeController!.text.trim());
        final bool canScheduleToday = !hasCompleteTime
            ? true
            : DateHelpers.isFutureDmyTime(todayStr, timeController!.text.trim(), isAm!);

        final todayIsWeekend = DateHelpers.isWeekendDmy(todayStr);
        final todayAllowed = canScheduleToday && (allowWeekend || !todayIsWeekend);

        late final DateTime opt1Date;
        late final DateTime opt2Date;
        late final String opt1Prefix;
        late final String opt2Prefix;

        if (canScheduleToday) {
          opt1Date = DateTime(now.year, now.month, now.day);
          opt2Date = opt1Date.add(const Duration(days: 1));
          opt1Prefix = 'Today';
          opt2Prefix = 'Tomorrow';
        } else {
          opt1Date = _nextValidDay(now.add(const Duration(days: 1)));
          opt2Date = _nextValidDay(opt1Date.add(const Duration(days: 1)));
          final tomorrowOnly = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
          opt1Prefix = (opt1Date.year == tomorrowOnly.year &&
                  opt1Date.month == tomorrowOnly.month &&
                  opt1Date.day == tomorrowOnly.day)
              ? 'Tomorrow'
              : DateHelpers.weekdayName(_formatDate(opt1Date));
          opt2Prefix = DateHelpers.weekdayName(_formatDate(opt2Date));

          if (trimmed == todayStr) {
            final fallbackStr = _formatDate(opt1Date);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (controller.text.trim() == todayStr) {
                controller.value = TextEditingValue(
                  text: fallbackStr,
                  selection: TextSelection.collapsed(offset: fallbackStr.length),
                );
              }
            });
          }
        }

        final opt1Str = _formatDate(opt1Date);
        final opt2Str = _formatDate(opt2Date);
        final opt1Day = DateHelpers.weekdayName(opt1Str);
        final opt2Day = DateHelpers.weekdayName(opt2Str);
        final isOpt1Selected = trimmed == opt1Str;
        final isOpt2Selected = trimmed == opt2Str;

        void selectDate(String dmy, {bool isToday = false}) {
          FocusManager.instance.primaryFocus?.unfocus();
          controller.value = TextEditingValue(
            text: dmy,
            selection: TextSelection.collapsed(offset: dmy.length),
          );
          if (isToday) onTodayPicked?.call();
        }

        final opt1Disabled = canScheduleToday && !todayAllowed;
        final opt2Disabled = canScheduleToday && !allowWeekend && DateHelpers.isWeekendDmy(opt2Str);

        String buildLabel(String prefix, String dayName, bool selected, bool disabled) {
          if (disabled) return '${_shortDay(dayName)} • Off';
          if (selected) return dayName;
          if (prefix == dayName) return dayName;
          return '$prefix (${_shortDay(dayName)})';
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [DateInputFormatter()],
              decoration: InputDecoration(
                hintText: 'DD/MM/YYYY',
                prefixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
                suffixIcon: IconButton(
                  tooltip: 'Open Calendar',
                  icon: Icon(Icons.calendar_month_rounded, size: 18, color: accent),
                  onPressed: () async {
                    FocusManager.instance.primaryFocus?.unfocus();
                    final res = await showModernCalendarDialog(
                      context: context,
                      initialDate: DateHelpers.parseDmy(trimmed),
                      title: 'Select Schedule Date',
                      allowPastDates: false,
                      allowWeekend: allowWeekend,
                      showClearButton: false,
                    );
                    if (res != null && res.date != null) {
                      final dmy = res.formattedDmy;
                      selectDate(dmy, isToday: dmy == todayStr);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _quickDateChip(
                    context,
                    label: buildLabel(opt1Prefix, opt1Day, isOpt1Selected, opt1Disabled),
                    isSelected: isOpt1Selected && !opt1Disabled,
                    isDisabled: opt1Disabled,
                    accent: accent,
                    onTap: opt1Disabled ? null : () => selectDate(opt1Str, isToday: canScheduleToday),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _quickDateChip(
                    context,
                    label: buildLabel(opt2Prefix, opt2Day, isOpt2Selected, opt2Disabled),
                    isSelected: isOpt2Selected && !opt2Disabled,
                    isDisabled: opt2Disabled,
                    accent: accent,
                    onTap: opt2Disabled ? null : () => selectDate(opt2Str),
                  ),
                ),
              ],
            ),
            if ((opt1Disabled || opt2Disabled) && weekdayStr.isEmpty) ...[
              const SizedBox(height: 4),
              Text(
                opt1Disabled && opt2Disabled
                    ? 'Today ($opt1Day) & Tomorrow ($opt2Day) are weekend off'
                    : (opt1Disabled
                        ? 'Today ($opt1Day) is weekend off'
                        : 'Tomorrow ($opt2Day) is weekend off'),
                style: TextStyle(
                  fontSize: 10.5,
                  color: AppTheme.textSecondary(context),
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            if (weekdayStr.isNotEmpty && !isOpt1Selected && !isOpt2Selected) ...[
              const SizedBox(height: 4),
              Text(
                weekdayStr,
                style: TextStyle(
                  fontSize: 12,
                  color: accent,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'Inter',
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _quickDateChip(
    BuildContext context, {
    required String label,
    required bool isSelected,
    bool isDisabled = false,
    required Color accent,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: isDisabled
              ? AppTheme.surfaceBg(context)
              : (isSelected
                  ? AppTheme.primaryBlue
                  : AppTheme.primaryBlue.withValues(alpha: 0.10)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isDisabled
                ? AppTheme.border(context)
                : (isSelected
                    ? AppTheme.primaryBlue
                    : AppTheme.primaryBlue.withValues(alpha: 0.25)),
          ),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: Text(
                label,
                key: ValueKey(label),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  color: isDisabled
                      ? AppTheme.textLight
                      : (isSelected ? Colors.white : accent),
                  fontWeight: FontWeight.w700,
                  fontFamily: 'Inter',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppTheme.primaryBlue),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontFamily: 'Outfit', fontSize: 14, fontWeight: FontWeight.w700,
            color: AppTheme.primaryBlue,
          ),
        ),
      ],
    );
  }
}

// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
//  RESEND MODAL
// â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
class _ResendModal extends StatefulWidget {
  final ScheduledEmail email;
  const _ResendModal({required this.email});

  @override
  State<_ResendModal> createState() => _ResendModalState();
}

class _ResendModalState extends State<_ResendModal> {
  final _dateController = TextEditingController();
  final _timeController = TextEditingController();
  bool _isAm = true;
  bool _isSubmitting = false;
  String? _dateMsg; bool _isDateErr = false;

  @override
  void initState() {
    super.initState();
    if (widget.email.scheduledTime.isNotEmpty) {
      final t = widget.email.scheduledTime;
      final parts = t.split(' ');
      if (parts.length == 2) {
        _timeController.text = parts[0];
        _isAm = parts[1] == 'AM';
      }
    }
    _dateController.addListener(_validateResendRealtime);
    _timeController.addListener(_validateResendRealtime);
  }

  void _validateResendRealtime() {
    if (!mounted) return;
    final d = _dateController.text.trim();
    final t = _timeController.text.trim();
    if (widget.email.type != 'Single' && DateHelpers.isWeekendDmy(d)) {
      setState(() {
        _dateMsg = 'Multiple & PDF schedules cannot run on Saturday or Sunday.';
        _isDateErr = true;
      });
      return;
    }
    if (DateHelpers.parseDmy(d) != null && t.length == 5 && !DateHelpers.isFutureDmyTime(d, t, _isAm)) {
      setState(() {
        _dateMsg = 'Selected time has already passed. Choose an upcoming time.';
        _isDateErr = true;
      });
      return;
    }
    if (_isDateErr) {
      setState(() {
        _dateMsg = null;
        _isDateErr = false;
      });
    }
  }

  @override
  void dispose() {
    _dateController.dispose();
    _timeController.dispose();
    super.dispose();
  }

  void _showMsg(String msg, {bool isError = true}) {
    if (!mounted) return;
    setState(() {
      _dateMsg = msg; _isDateErr = isError;
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() { _dateMsg = null; });
    });
  }

  Widget _buildFieldMsg() {
    if (_dateMsg == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _isDateErr ? AppTheme.errorRed.withOpacity(0.1) : AppTheme.successGreen.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _isDateErr ? AppTheme.errorRed.withOpacity(0.3) : AppTheme.successGreen.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(_isDateErr ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
              color: _isDateErr ? AppTheme.errorRed : AppTheme.successGreen, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(_dateMsg!, style: TextStyle(color: _isDateErr ? AppTheme.errorRed : AppTheme.successGreen, fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13))),
        ],
      ),
    ).animate().fade().slideY(begin: -0.2, end: 0);
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!DateHelpers.isFutureDmyTime(_dateController.text, _timeController.text, _isAm)) { _showMsg('Enter a valid future date and time.'); return; }
    
    final originalName = widget.email.scheduleName ?? 'Resend Schedule';
    final resendName = originalName.contains('(Resend)') ? originalName : '$originalName (Resend)';
    final newEmail = widget.email.copyWith(
      id: widget.email.id, // Overwrite existing schedule
      scheduleName: resendName,
      status: 'Scheduled',
      createdAt: DateHelpers.todayDmy(),
      scheduledDate: _dateController.text,
      scheduledTime: '${_timeController.text} ${_isAm ? "AM" : "PM"}',
      sentCount: 0,
      recipientStatuses: {}, // Clears the ticks for the new schedule
      lastSentDate: '',
      recipients: widget.email.recipients.toSet().toList(),
      // testing: weekend sending enabled until user asks to restore weekday-only
      forceWeekend: true,
      clearQueuedAfter: true,
      resentAt: '${DateHelpers.todayDmy()} • ${DateHelpers.formatTime(DateTime.now())}',
    );
    
    setState(() => _isSubmitting = true);
    try {
      String? submitError;
      final ok = await VideoProgressDialog.show(
        context: context,
        assetPath: 'assets/scheduling_loader.mp4',
        title: 'Resending Schedule...',
        subtitle: 'Updating your schedule & syncing cloud dispatch.\nYou can minimize the app safely — it finishes in the background.',
        task: () async {
          await BackendService.deleteCampaign(widget.email.id);
          await BackendService.createCampaign(newEmail);
        },
        onError: (e) => submitError = e.toString().replaceFirst('Exception: ', ''),
      );
      if (ok == true && mounted) {
        Navigator.pop(context);
      } else if (submitError != null && mounted) {
        _showMsg(submitError!);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      backgroundColor: AppTheme.cardBg(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: AppTheme.border(context)),
      ),
      elevation: 10,
      child: GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Resend Email',
                            style: TextStyle(fontFamily: 'Outfit', fontSize: 20, fontWeight: FontWeight.w700, color: AppTheme.textPrimary(context)),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryBlue.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.25)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.label_outline_rounded, size: 14, color: AppTheme.primaryBlue),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    (widget.email.scheduleName != null && widget.email.scheduleName!.trim().isNotEmpty)
                                        ? widget.email.scheduleName!.trim()
                                        : (widget.email.subject.trim().isNotEmpty ? widget.email.subject.trim() : widget.email.senderEmail),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontFamily: 'Outfit', fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 32, height: 32,
                        decoration: BoxDecoration(color: AppTheme.surfaceBg(context), borderRadius: BorderRadius.circular(8)),
                        child: Icon(Icons.close, size: 18, color: AppTheme.textSecondary(context)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Schedule Date & Time', style: TextStyle(fontFamily: 'Outfit', fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue)),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _DateFieldWithQuickButtons(
                        controller: _dateController,
                        timeController: _timeController,
                        isAm: _isAm,
                        allowWeekend: widget.email.type == 'Single',
                        onTodayPicked: () {
                          if (DateTime.now().hour >= 12 && _isAm) {
                            setState(() => _isAm = false);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _timeController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [TimeInputFormatter()],
                            decoration: const InputDecoration(
                              hintText: 'HH:MM',
                              prefixIcon: Icon(Icons.access_time_rounded, size: 18),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    FocusManager.instance.primaryFocus?.unfocus();
                                    setState(() => _isAm = true);
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    decoration: BoxDecoration(
                                      color: _isAm ? AppTheme.primaryBlue : AppTheme.surfaceBg(context),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: _isAm ? AppTheme.primaryBlue : AppTheme.border(context)),
                                    ),
                                    child: Center(
                                      child: Text(
                                        'AM',
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: _isAm ? Colors.white : AppTheme.textSecondary(context),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    FocusManager.instance.primaryFocus?.unfocus();
                                    setState(() => _isAm = false);
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    decoration: BoxDecoration(
                                      color: !_isAm ? AppTheme.primaryBlue : AppTheme.surfaceBg(context),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: !_isAm ? AppTheme.primaryBlue : AppTheme.border(context)),
                                    ),
                                    child: Center(
                                      child: Text(
                                        'PM',
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: !_isAm ? Colors.white : AppTheme.textSecondary(context),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                _buildFieldMsg(),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: _isSubmitting
                        ? const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                              ),
                              SizedBox(width: 10),
                              Text('Resending...', style: TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.bold)),
                            ],
                          )
                        : const Text('Resend Schedule', style: TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedDropdownPicker extends StatelessWidget {
  final IconData icon;
  final String hint;
  final List<TemplateItem> items;
  final TemplateItem? selected;
  final ValueChanged<TemplateItem?> onSelected;

  const _AnimatedDropdownPicker({
    required this.icon,
    required this.hint,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  void _showPicker(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
    showBlurredDialog(
      context: context,
      builder: (ctx) {
        return Center(
          child: Container(
            width: min(MediaQuery.of(ctx).size.width * 0.88, 420),
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.62),
            margin: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(ctx).withValues(alpha: AppTheme.isDark(ctx) ? 0.94 : 0.96),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppTheme.border(ctx)),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.14),
                  blurRadius: 30,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Icon(icon, color: AppTheme.primaryBlue, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Select ${hint.replaceAll('Select ', '')}',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary(ctx),
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(Icons.close_rounded, size: 20, color: AppTheme.textSecondary(ctx)),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: AppTheme.border(ctx)),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          'No saved items yet.',
                          style: TextStyle(fontFamily: 'Inter', color: AppTheme.textSecondary(ctx)),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: items.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: AppTheme.border(ctx)),
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final isSelected = selected == item;
                            return ListTile(
                              onTap: () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                onSelected(item);
                                Navigator.pop(ctx);
                              },
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppTheme.primaryBlue.withValues(alpha: 0.14)
                                      : AppTheme.surfaceBg(ctx),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  icon,
                                  color: isSelected ? AppTheme.primaryBlue : AppTheme.textSecondary(ctx),
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                item.name,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 15,
                                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                  color: isSelected ? AppTheme.primaryBlue : AppTheme.textPrimary(ctx),
                                ),
                              ),
                              trailing: isSelected
                                  ? const Icon(Icons.check_circle_rounded, color: AppTheme.primaryBlue)
                                  : null,
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ).then((_) {
      FocusManager.instance.primaryFocus?.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FocusManager.instance.primaryFocus?.unfocus();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasSelection = selected != null;
    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        _showPicker(context);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppTheme.surfaceBg(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: hasSelection
                ? AppTheme.primaryBlue.withValues(alpha: 0.5)
                : AppTheme.border(context),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: hasSelection ? AppTheme.primaryBlue : AppTheme.textSecondary(context)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                selected?.name ?? hint,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: hasSelection ? FontWeight.w600 : FontWeight.w400,
                  color: hasSelection ? AppTheme.textPrimary(context) : AppTheme.textSecondary(context),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: AppTheme.textSecondary(context)),
          ],
        ),
      ),
    );
  }
}

// â”€â”€ Conflict Resolution Option Widget â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
class _ConflictOption extends StatefulWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _ConflictOption({required this.icon, required this.color, required this.title, required this.subtitle, required this.onTap});
  @override
  State<_ConflictOption> createState() => _ConflictOptionState();
}

class _ConflictOptionState extends State<_ConflictOption> {
  bool _hovered = false;
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _hovered = true),
      onTapUp: (_) => setState(() => _hovered = false),
      onTapCancel: () => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _hovered ? widget.color.withOpacity(0.12) : widget.color.withOpacity(0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: widget.color.withOpacity(_hovered ? 0.5 : 0.25)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(color: widget.color.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
              child: Icon(widget.icon, color: widget.color, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title, style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 14, color: widget.color)),
                  const SizedBox(height: 3),
                  Text(widget.subtitle, style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textMid, height: 1.4)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: widget.color.withOpacity(0.6)),
          ],
        ),
      ),
    );
  }
}
