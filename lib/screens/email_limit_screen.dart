import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/scheduled_email.dart';
import '../services/backend_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../utils/date_helpers.dart';
import '../widgets/glass_widgets.dart';

class EmailLimitScreen extends StatefulWidget {
  const EmailLimitScreen({super.key});

  @override
  State<EmailLimitScreen> createState() => _EmailLimitScreenState();
}

class _EmailLimitScreenState extends State<EmailLimitScreen>
    with TickerProviderStateMixin {
  static const int _dailyCap = 50;

  Map<String, int> _todayLimits = {};
  Map<String, Map<String, int>> _history = {};
  String _selectedDate = 'Today'; // 'Total' | 'Today' | 'DD/MM/YYYY' | 'All'
  String? _openDateDropdown; // 'Previous' | 'Future' | null
  String _statusFilter = 'All'; // 'All' | 'Safe' | 'Near' | 'Full' | 'Unused'
  String? _activeChartSender;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _dateSearchCtrl = TextEditingController();
  int _totalDeviceSent = 0;
  final Map<String, int> _totalBySender = {};

  bool _isLoading = false;
  bool _isOffline = false;
  Timer? _refreshTimer;
  StreamSubscription<void>? _realtimeSub;
  late AnimationController _spinController;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _searchCtrl.addListener(() => setState(() {}));
    _dateSearchCtrl.addListener(() => setState(() {}));
    BackendService.cloudStatus.addListener(_onCloudStatusChanged);
    _isOffline = BackendService.cloudStatus.value == CloudStatus.offline;
    _seedAndRefreshLimits();
    _realtimeSub = BackendService.onDataChanged.listen((_) => _loadLimits(silent: true));
    _refreshTimer = Timer.periodic(const Duration(seconds: 12), (_) => _loadLimits(silent: true));
    _scheduleMidnightReset();
  }

  void _onCloudStatusChanged() {
    if (!mounted) return;
    final offline = BackendService.cloudStatus.value == CloudStatus.offline;
    if (offline != _isOffline) {
      setState(() => _isOffline = offline);
      if (!offline) unawaited(_loadLimits(silent: true));
    }
  }

  Future<void> _seedAndRefreshLimits() async {
    if (BackendService.cloudStatus.value == CloudStatus.offline) {
      if (mounted) {
        setState(() {
          _isOffline = true;
          _todayLimits = {};
          _history = {};
          _isLoading = false;
        });
      }
      return;
    }
    if (BackendService.cachedDailyLimits != null) {
      final todayKey = DateHelpers.todayDmy();
      final memLimits = Map<String, int>.from(BackendService.cachedDailyLimits!);
      final seededHistory = <String, Map<String, int>>{todayKey: memLimits};
      final memCampaigns = BackendService.cachedCampaigns ?? const <ScheduledEmail>[];
      final upcoming = BackendService.computeUpcomingReservedByDate(memCampaigns);
      for (final entry in upcoming.entries) {
        if (entry.key == todayKey) continue;
        final futureMap = Map<String, int>.from(entry.value)..removeWhere((_, v) => v <= 0);
        if (futureMap.isNotEmpty) seededHistory[entry.key] = futureMap;
      }
      _todayLimits = memLimits;
      _history = seededHistory;
      _isLoading = false;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final isV2 = prefs.getBool('device_sent_tracker_v2') ?? false;
      final cachedTotal = isV2 ? (prefs.getInt('device_total_sent_v2') ?? 0) : 0;
      final rawSenderTotals = isV2 ? prefs.getString('device_sender_totals_v2') : null;
      final cachedSenders = await StorageService.getSenderEmails();
      final seededTotals = <String, int>{
        for (final s in cachedSenders)
          if (s.trim().isNotEmpty) s.trim().toLowerCase(): 0,
      };
      if (rawSenderTotals != null && rawSenderTotals.isNotEmpty) {
        (jsonDecode(rawSenderTotals) as Map<String, dynamic>).forEach((k, v) {
          seededTotals[k] = (v as num).toInt();
        });
      }
      if (mounted) {
        setState(() {
          _totalDeviceSent = cachedTotal;
          _totalBySender
            ..clear()
            ..addAll(seededTotals);
        });
      }
    } catch (_) {}
    if (BackendService.cachedDailyLimits == null) {
      await BackendService.warmCacheFromDisk();
      final savedHistory = await StorageService.getDailyLimitsHistory();
      final todayKey = DateHelpers.todayDmy();
      final upcoming = BackendService.computeUpcomingReservedByDate(
        BackendService.cachedCampaigns ?? const <ScheduledEmail>[],
      );
      for (final entry in upcoming.entries) {
        if (entry.key == todayKey) continue;
        final futureMap = Map<String, int>.from(entry.value)..removeWhere((_, v) => v <= 0);
        if (futureMap.isNotEmpty) savedHistory[entry.key] = futureMap;
      }
      if (mounted) {
        final cachedLimits = BackendService.cachedDailyLimits ?? savedHistory[todayKey] ?? <String, int>{};
        setState(() {
          _todayLimits = Map<String, int>.from(cachedLimits);
          _history = savedHistory.isNotEmpty ? savedHistory : {todayKey: _todayLimits};
          _isLoading = false;
        });
      }
    } else {
      final diskHistory = await StorageService.getDailyLimitsHistory();
      final todayKey = DateHelpers.todayDmy();
      if (mounted && diskHistory.isNotEmpty) {
        setState(() {
          for (final entry in diskHistory.entries) {
            if (entry.key == todayKey) continue;
            final prevMap = Map<String, int>.from(entry.value)..removeWhere((_, v) => v <= 0);
            if (prevMap.isNotEmpty) _history.putIfAbsent(entry.key, () => prevMap);
          }
        });
      }
    }
    await _loadLimits(silent: true);
  }

  void _scheduleMidnightReset() {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1, 0, 0, 1);
    Future.delayed(midnight.difference(now), () {
      if (mounted) {
        _loadLimits();
        _scheduleMidnightReset();
      }
    });
  }

  @override
  void dispose() {
    BackendService.cloudStatus.removeListener(_onCloudStatusChanged);
    _realtimeSub?.cancel();
    _refreshTimer?.cancel();
    _spinController.dispose();
    _searchCtrl.dispose();
    _dateSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openDateCalendar() async {
    final existing = DateHelpers.parseDmy(_dateSearchCtrl.text.trim());
    final res = await showModernCalendarDialog(
      context: context,
      initialDate: existing,
      highlightedDmyDates: {..._history.keys, DateHelpers.todayDmy()},
      title: 'Filter Limits by Date',
    );
    if (!mounted || res == null) return;
    if (res.cleared) {
      _dateSearchCtrl.clear();
    } else if (res.date != null) {
      _dateSearchCtrl.text = res.formattedDmy;
    }
  }

  Future<void> _loadLimits({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);

    try {
      final results = await Future.wait([
        BackendService.fetchDailyLimits().timeout(const Duration(seconds: 10)),
        StorageService.getSenderEmails(),
        BackendService.fetchCampaigns().timeout(const Duration(seconds: 10), onTimeout: () => <ScheduledEmail>[]),
        StorageService.getDailyLimitsHistory(),
      ]);

      final live = results[0] as Map<String, int>;
      final savedSenders = results[1] as List<String>;
      final campaigns = results[2] as List<ScheduledEmail>;
      final savedHistory = results[3] as Map<String, Map<String, int>>;

      // Track actual sent emails on this device starting from 0 (never counting scheduled/reserved slots).
      final prefs = await SharedPreferences.getInstance();
      final isV2 = prefs.getBool('device_sent_tracker_v2') ?? false;
      final observedRaw = prefs.getString('sent_counts_by_campaign_v2');
      final senderTotalsRaw = prefs.getString('device_sender_totals_v2');
      final observedByCampaign = <String, int>{};
      final senderTotals = <String, int>{};
      if (isV2) {
        if (observedRaw != null && observedRaw.isNotEmpty) {
          (jsonDecode(observedRaw) as Map<String, dynamic>).forEach((k, v) {
            observedByCampaign[k] = (v as num).toInt();
          });
        }
        if (senderTotalsRaw != null && senderTotalsRaw.isNotEmpty) {
          (jsonDecode(senderTotalsRaw) as Map<String, dynamic>).forEach((k, v) {
            senderTotals[k] = (v as num).toInt();
          });
        }
      }

      int deviceTotal = isV2 ? (prefs.getInt('device_total_sent_v2') ?? 0) : 0;
      for (final c in campaigns) {
        if (c.sentCount <= 0) continue;
        final prev = observedByCampaign[c.id] ?? 0;
        if (c.sentCount > prev) {
          final delta = c.sentCount - prev;
          deviceTotal += delta;
          final sKey = c.senderEmail.trim().toLowerCase();
          if (sKey.isNotEmpty) {
            senderTotals[sKey] = (senderTotals[sKey] ?? 0) + delta;
          }
          observedByCampaign[c.id] = c.sentCount;
        }
      }
      // On initial v2 seed, ensure live today sent counts are reflected if no campaign delta ran yet.
      if (!isV2) {
        for (final e in live.entries) {
          final key = e.key.trim().toLowerCase();
          if (key.isEmpty || e.value <= 0) continue;
          final current = senderTotals[key] ?? 0;
          if (e.value > current) {
            deviceTotal += (e.value - current);
            senderTotals[key] = e.value;
          }
        }
      }
      await prefs.setBool('device_sent_tracker_v2', true);
      await prefs.setInt('device_total_sent_v2', deviceTotal);
      await prefs.setString('sent_counts_by_campaign_v2', jsonEncode(observedByCampaign));
      await prefs.setString('device_sender_totals_v2', jsonEncode(senderTotals));

      final merged = <String, int>{};
      for (final s in savedSenders) {
        final key = s.trim().toLowerCase();
        if (key.isNotEmpty) merged.putIfAbsent(key, () => 0);
      }
      for (final c in campaigns) {
        final key = c.senderEmail.trim().toLowerCase();
        if (key.isNotEmpty) merged.putIfAbsent(key, () => 0);
      }
      for (final e in live.entries) {
        final key = e.key.trim().toLowerCase();
        if (key.isNotEmpty) merged[key] = e.value;
      }

      final upcomingReserved = BackendService.computeUpcomingReservedByDate(campaigns);
      final todayKey = DateHelpers.todayDmy();

      // Today tab shows ONLY actual emails sent today (0 when none sent); Future/Previous show ONLY active accounts for those dates.
      final cleanHistory = <String, Map<String, int>>{};
      for (final entry in savedHistory.entries) {
        if (entry.key == todayKey) continue;
        final filteredDay = Map<String, int>.from(entry.value)..removeWhere((_, v) => v <= 0);
        if (filteredDay.isNotEmpty) cleanHistory[entry.key] = filteredDay;
      }
      cleanHistory[todayKey] = Map<String, int>.from(merged);
      for (final entry in upcomingReserved.entries) {
        if (entry.key == todayKey) continue;
        final dayMap = Map<String, int>.from(entry.value)..removeWhere((_, v) => v <= 0);
        if (dayMap.isNotEmpty) cleanHistory[entry.key] = dayMap;
      }
      savedHistory
        ..clear()
        ..addAll(cleanHistory);

      if (mounted) {
        for (final k in merged.keys) {
          senderTotals.putIfAbsent(k, () => 0);
        }
        setState(() {
          _todayLimits = merged;
          _history = savedHistory;
          _totalDeviceSent = deviceTotal;
          _totalBySender
            ..clear()
            ..addAll(senderTotals);
          _isOffline = false;
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isOffline = true;
          _history = {};
          _todayLimits = {};
          _totalBySender.clear();
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    _spinController.repeat();
    await _loadLimits();
    _spinController.stop();
    _spinController.reset();
  }

  int _effectiveCap(int totalEmailSum, int accountCount) {
    final isAllDays = _selectedDate == 'All' || _selectedDate == 'Total';
    if (isAllDays && totalEmailSum > 0 && accountCount > 0) {
      return math.max(1, (totalEmailSum / accountCount).ceil());
    }
    return _dailyCap;
  }

  String _statusFor(int count, int totalEmailSum, int accountCount) {
    if (count <= 0) return 'Unused';
    final cap = _effectiveCap(totalEmailSum, accountCount);
    final warnAt = math.max(1, (cap * 0.62).round());
    if (count >= cap) return 'Full';
    if (count >= warnAt) return 'Near';
    return 'Safe';
  }

  Color _colorFor(int count, [int totalEmailSum = 0, int accountCount = 0]) {
    if (count <= 0) return AppTheme.primaryBlue;
    final cap = _effectiveCap(totalEmailSum, accountCount);
    final warnAt = math.max(1, (cap * 0.62).round());
    final midAt = math.max(1, (cap * 0.42).round());
    if (count >= cap) return AppTheme.errorRed;
    if (count >= warnAt) return AppTheme.warningAmber;
    if (count >= midAt) return const Color(0xFFF97316);
    return AppTheme.successGreen;
  }

  String _todayLabel() {
    final now = DateTime.now();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${weekdays[now.weekday - 1]}, ${now.day} ${months[now.month - 1]} ${now.year}';
  }

  Map<String, int> get _activeDataset {
    final typedDate = _dateSearchCtrl.text.trim().replaceAll('-', '/');
    if (typedDate.isNotEmpty) {
      final matchedKeys = _history.keys.where((k) => k.contains(typedDate)).toList();
      if (matchedKeys.isEmpty) {
        if (DateHelpers.todayDmy().contains(typedDate)) return _todayLimits;
        return const <String, int>{};
      }
      if (matchedKeys.length == 1) {
        return _history[matchedKeys.first] ?? const <String, int>{};
      }
      final combined = <String, int>{};
      for (final k in matchedKeys) {
        for (final entry in (_history[k] ?? const <String, int>{}).entries) {
          combined[entry.key] = (combined[entry.key] ?? 0) + entry.value;
        }
      }
      return combined;
    }
    if (_selectedDate == 'Total') {
      if (_totalBySender.isNotEmpty) return _totalBySender;
      return _todayLimits;
    }
    if (_selectedDate == 'Today') return _todayLimits;
    if (_selectedDate == 'All') {
      final totals = <String, int>{};
      for (final dayMap in _history.values) {
        for (final entry in dayMap.entries) {
          totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
        }
      }
      for (final k in _todayLimits.keys) {
        totals.putIfAbsent(k, () => 0);
      }
      return totals;
    }
    return _history[_selectedDate] ?? _todayLimits;
  }

  List<MapEntry<String, int>> _filterEntries(Map<String, int> dataset, int totalEmailSum) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final accountCount = dataset.length;
    final entries = dataset.entries.where((e) {
      if (q.isNotEmpty && !e.key.contains(q)) return false;
      if (_statusFilter == 'All') return true;
      return _statusFor(e.value, totalEmailSum, accountCount) == _statusFilter;
    }).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final todayKey = DateHelpers.todayDmy();
    final todayDt = DateHelpers.parseDmy(todayKey);
    final previousDates = _history.keys.where((d) {
      if (d == todayKey) return false;
      final parsed = DateHelpers.parseDmy(d);
      if (parsed == null || todayDt == null) return false;
      return parsed.isBefore(todayDt);
    }).toList()
      ..sort((a, b) => DateHelpers.parseDmy(a)!.compareTo(DateHelpers.parseDmy(b)!));
    final futureDates = _history.keys.where((d) {
      if (d == todayKey) return false;
      final parsed = DateHelpers.parseDmy(d);
      if (parsed == null || todayDt == null) return false;
      return parsed.isAfter(todayDt);
    }).toList()
      ..sort((a, b) => DateHelpers.parseDmy(a)!.compareTo(DateHelpers.parseDmy(b)!));
    final dataset = _activeDataset;
    final totalUsed = _selectedDate == 'Total'
        ? math.max(_totalDeviceSent, dataset.values.fold<int>(0, (sum, v) => sum + v))
        : dataset.values.fold<int>(0, (sum, v) => sum + v);
    final entries = _filterEntries(dataset, totalUsed);
    final isAllDays = _selectedDate == 'All' || _selectedDate == 'Total';
    final effectiveCap = _effectiveCap(totalUsed, dataset.length);
    final rawCapacity = isAllDays
        ? dataset.length * effectiveCap
        : dataset.length * _dailyCap;
    final remainingTotal = (rawCapacity - totalUsed).clamp(0, rawCapacity);
    final capacityPct = rawCapacity == 0 ? 0.0 : (totalUsed / rawCapacity).clamp(0.0, 1.0);
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;

    // Distribution buckets for PowerBI stacked bar
    int safeCount = 0, nearCount = 0, fullCount = 0, unusedCount = 0;
    for (final v in dataset.values) {
      switch (_statusFor(v, totalUsed, dataset.length)) {
        case 'Full':
          fullCount++;
          break;
        case 'Near':
          nearCount++;
          break;
        case 'Safe':
          safeCount++;
          break;
        default:
          unusedCount++;
      }
    }

    final hoveredEntry = _activeChartSender != null
        ? entries.where((e) => e.key == _activeChartSender).firstOrNull
        : (entries.isNotEmpty ? entries.first : null);

    return Scaffold(
      backgroundColor: AppTheme.surfaceBg(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        flexibleSpace: buildGlassAppBarBackground(),
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: AppTheme.textPrimary(context)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Email Limits & Analytics',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: AppTheme.textPrimary(context),
              ),
            ),
            Row(
              children: [
                Icon(Icons.calendar_today_rounded, size: 11, color: accent),
                const SizedBox(width: 4),
                Text(
                  _todayLabel(),
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: accent,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          AnimatedBuilder(
            animation: _spinController,
            builder: (_, child) => Transform.rotate(
              angle: _spinController.value * 6.283,
              child: child,
            ),
            child: IconButton(
              icon: Icon(Icons.refresh_rounded, color: accent),
              onPressed: _refresh,
              tooltip: 'Refresh',
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: AppTheme.border(context)),
        ),
      ),
      body: _isOffline
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: AppTheme.errorRed.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.wifi_off_rounded, size: 34, color: AppTheme.errorRed),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Internet Not Connected',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Connect to the internet to view accurate real-time email limits.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppTheme.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 18),
                    ElevatedButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ResponsiveCenter(
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  // ── Executive Power BI KPI Banner ────────────────────────
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOutCubic,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: child,
                        ),
                        child: Container(
                          key: ValueKey('kpi_${_selectedDate}_$totalUsed'),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF1D4ED8), Color(0xFF2563EB), Color(0xFF0EA5E9)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primaryBlue.withValues(alpha: 0.24),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              if (_selectedDate == 'Total')
                                Container(
                                  width: 58,
                                  height: 58,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                                  ),
                                  child: const Icon(Icons.all_inclusive_rounded, color: Colors.white, size: 28),
                                )
                              else
                                TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0, end: capacityPct),
                                  duration: const Duration(milliseconds: 520),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, val, _) => SizedBox(
                                    width: 66,
                                    height: 66,
                                    child: CustomPaint(
                                      painter: _CapacityRingPainter(progress: val),
                                      child: Center(
                                        child: Text(
                                          '${(val * 100).toStringAsFixed(0)}%',
                                          style: const TextStyle(
                                            fontFamily: 'Outfit',
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _selectedDate == 'Total'
                                          ? 'Total Emails Sent (All Time • Incl. Resends)'
                                          : (_selectedDate == 'Today'
                                              ? 'Today Quota (Sent + Reserved)'
                                              : (_selectedDate == 'All' ? 'All Saved Days' : 'Quota on $_selectedDate')),
                                      style: const TextStyle(fontFamily: 'Inter', fontSize: 11, color: Colors.white70),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _selectedDate == 'Total'
                                          ? '$totalUsed sent'
                                          : '$totalUsed / $rawCapacity',
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        if (_selectedDate != 'Total') _kpiBadge('$remainingTotal left'),
                                        _kpiBadge('${dataset.length} accounts'),
                                        _kpiBadge('${safeCount + nearCount + fullCount} active'),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // ── PowerBI Distribution Breakdown ───────────────────────
                  if (dataset.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppTheme.border(context)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Account Health Breakdown',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary(context),
                                    ),
                                  ),
                                  Text(
                                    _statusFilter == 'All' ? 'Tap to filter' : 'Filter: $_statusFilter',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 11,
                                      fontWeight: _statusFilter == 'All' ? FontWeight.normal : FontWeight.w600,
                                      color: _statusFilter == 'All' ? AppTheme.textSecondary(context) : accent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  height: 10,
                                  child: Row(
                                    children: [
                                      if (safeCount > 0)
                                        Expanded(flex: safeCount, child: Container(color: AppTheme.successGreen)),
                                      if (nearCount > 0)
                                        Expanded(flex: nearCount, child: Container(color: AppTheme.warningAmber)),
                                      if (fullCount > 0)
                                        Expanded(flex: fullCount, child: Container(color: AppTheme.errorRed)),
                                      if (unusedCount > 0)
                                        Expanded(flex: unusedCount, child: Container(color: AppTheme.primaryBlue.withValues(alpha: 0.25))),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  _legendFilter('All', 'All (${dataset.length})', accent),
                                  _legendFilter('Safe', 'Safe ($safeCount)', AppTheme.successGreen),
                                  _legendFilter('Near', 'Near ($nearCount)', AppTheme.warningAmber),
                                  _legendFilter('Full', 'Full ($fullCount)', AppTheme.errorRed),
                                  _legendFilter('Unused', 'Unused ($unusedCount)', AppTheme.primaryBlue),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ── Date Filter Chips + Search ───────────────────────────
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Column(
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _dateFilterChip(
                                  context,
                                  label: 'Total Sent ($_totalDeviceSent)',
                                  selected: _selectedDate == 'Total',
                                  onTap: () => setState(() {
                                    _selectedDate = 'Total';
                                    _openDateDropdown = null;
                                  }),
                                ),
                                const SizedBox(width: 6),
                                _dateDropdownChip(
                                  context,
                                  label: previousDates.contains(_selectedDate)
                                      ? _selectedDate
                                      : 'Previous (${previousDates.length})',
                                  isActive: previousDates.contains(_selectedDate),
                                  isOpen: _openDateDropdown == 'Previous',
                                  onTap: () => setState(() {
                                    _openDateDropdown = _openDateDropdown == 'Previous' ? null : 'Previous';
                                  }),
                                ),
                                const SizedBox(width: 6),
                                _dateFilterChip(
                                  context,
                                  label: 'All Days',
                                  selected: _selectedDate == 'All',
                                  onTap: () => setState(() {
                                    _selectedDate = 'All';
                                    _openDateDropdown = null;
                                  }),
                                ),
                                const SizedBox(width: 6),
                                _dateFilterChip(
                                  context,
                                  label: 'Today',
                                  selected: _selectedDate == 'Today',
                                  onTap: () => setState(() {
                                    _selectedDate = 'Today';
                                    _openDateDropdown = null;
                                  }),
                                ),
                                const SizedBox(width: 6),
                                _dateDropdownChip(
                                  context,
                                  label: futureDates.contains(_selectedDate)
                                      ? _selectedDate
                                      : 'Future (${futureDates.length})',
                                  isActive: futureDates.contains(_selectedDate),
                                  isOpen: _openDateDropdown == 'Future',
                                  onTap: () => setState(() {
                                    _openDateDropdown = _openDateDropdown == 'Future' ? null : 'Future';
                                  }),
                                ),
                              ],
                            ),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: _openDateDropdown == null
                                ? const SizedBox.shrink()
                                : Builder(builder: (_) {
                                    final list = _openDateDropdown == 'Previous' ? previousDates : futureDates;
                                    return Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(top: 8),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: AppTheme.cardBg(context),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: AppTheme.border(context)),
                                      ),
                                      child: list.isEmpty
                                          ? Text(
                                              _openDateDropdown == 'Previous'
                                                  ? 'No previous days saved yet.'
                                                  : 'No future scheduled days yet.',
                                              style: TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 12,
                                                color: AppTheme.textSecondary(context),
                                              ),
                                            )
                                          : Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: list.map((d) {
                                                final sel = _selectedDate == d;
                                                return _dateFilterChip(
                                                  context,
                                                  label: d,
                                                  selected: sel,
                                                  onTap: () => setState(() {
                                                    _selectedDate = d;
                                                    _openDateDropdown = null;
                                                  }),
                                                );
                                              }).toList(),
                                            ),
                                    );
                                  }),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  decoration: InputDecoration(
                                    hintText: 'Search sender email...',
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
                                    color: _dateSearchCtrl.text.isNotEmpty ? accent : AppTheme.cardBg(context),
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
                        ],
                      ),
                    ),
                  ),

                  // ── Interactive PowerBI Column Chart with Hover Tooltip ──
                  if (entries.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppTheme.border(context)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.bar_chart_rounded, size: 18, color: accent),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Sender Capacity Chart',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: AppTheme.textPrimary(context),
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    'Hover / Tap bar',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 11,
                                      color: AppTheme.textSecondary(context),
                                    ),
                                  ),
                                ],
                              ),
                              if (hoveredEntry != null) ...[
                                const SizedBox(height: 10),
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: _colorFor(hoveredEntry.value, totalUsed, dataset.length).withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _colorFor(hoveredEntry.value, totalUsed, dataset.length).withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          hoveredEntry.key,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textPrimary(context),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isAllDays
                                            ? '${hoveredEntry.value}/$effectiveCap avg'
                                            : '${hoveredEntry.value}/$_dailyCap • ${math.max(0, _dailyCap - hoveredEntry.value)} left',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: _colorFor(hoveredEntry.value, totalUsed, dataset.length),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),
                              SizedBox(
                                height: 148,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: entries.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                                  itemBuilder: (context, idx) {
                                    final item = entries[idx];
                                    final cap = isAllDays
                                        ? math.max(effectiveCap, entries.first.value)
                                        : _dailyCap;
                                    final ratio = (item.value / cap).clamp(0.0, 1.0);
                                    final c = _colorFor(item.value, totalUsed, dataset.length);
                                    final isSelected = hoveredEntry?.key == item.key;
                                    final shortName = item.key.split('@').first;
                                    return MouseRegion(
                                      onEnter: (_) => setState(() => _activeChartSender = item.key),
                                      child: GestureDetector(
                                        onTap: () => setState(() => _activeChartSender = item.key),
                                        child: AnimatedScale(
                                          scale: isSelected ? 1.07 : 1.0,
                                          duration: const Duration(milliseconds: 160),
                                          curve: Curves.easeOutCubic,
                                          child: SizedBox(
                                            width: 56,
                                            child: Column(
                                              mainAxisAlignment: MainAxisAlignment.end,
                                              children: [
                                                Text(
                                                  '${item.value}',
                                                  style: TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                    color: c,
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Expanded(
                                                  child: Container(
                                                    width: 26,
                                                    alignment: Alignment.bottomCenter,
                                                    decoration: BoxDecoration(
                                                      color: c.withValues(alpha: 0.12),
                                                      borderRadius: BorderRadius.circular(9),
                                                      border: isSelected
                                                          ? Border.all(color: c, width: 1.5)
                                                          : null,
                                                    ),
                                                    child: TweenAnimationBuilder<double>(
                                                      tween: Tween(begin: 0, end: ratio),
                                                      duration: const Duration(milliseconds: 420),
                                                      curve: Curves.easeOutCubic,
                                                      builder: (ctx, animVal, _) => FractionallySizedBox(
                                                        heightFactor: animVal > 0 ? animVal.clamp(0.06, 1.0) : 0.0,
                                                        widthFactor: 1,
                                                        child: Container(
                                                          decoration: BoxDecoration(
                                                            gradient: LinearGradient(
                                                              colors: [c, c.withValues(alpha: 0.72)],
                                                              begin: Alignment.topCenter,
                                                              end: Alignment.bottomCenter,
                                                            ),
                                                            borderRadius: BorderRadius.circular(8),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  shortName,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontFamily: 'Inter',
                                                    fontSize: 10,
                                                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                                    color: isSelected ? c : AppTheme.textSecondary(context),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // ── Hoverable Per-Account Quota Cards ────────────────────
                  entries.isEmpty
                      ? SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                dataset.isEmpty
                                    ? 'No sender accounts saved yet.\nAuthenticate or schedule an email to track its 50/day limit.'
                                    : 'No accounts match the selected filter.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  color: AppTheme.textSecondary(context),
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        )
                      : SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                final sender = entries[index].key;
                                final count = entries[index].value;
                                return RepaintBoundary(
                                  child: _HoverableQuotaCard(
                                    sender: sender,
                                    count: count,
                                    dailyCap: effectiveCap,
                                    isAllDays: isAllDays,
                                    color: _colorFor(count, totalUsed, dataset.length),
                                    selected: _activeChartSender == sender,
                                    onTap: () => setState(() => _activeChartSender = sender),
                                  ),
                                );
                              },
                              childCount: entries.length,
                            ),
                          ),
                        ),

                  // ── Reset info ───────────────────────────────────────────
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryBlue.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.18)),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline_rounded, size: 16, color: accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Every sender has a 50/day cap. Daily counts reset at 12:00 AM.',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  color: accent,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _legendFilter(String filterKey, String label, Color color) {
    final active = _statusFilter == filterKey;
    return GestureDetector(
      onTap: () => setState(() => _statusFilter = active ? 'All' : filterKey),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? color : Colors.transparent),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? color : AppTheme.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dateFilterChip(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : AppTheme.textPrimary(context),
        ),
      ),
      selected: selected,
      selectedColor: AppTheme.primaryBlue,
      backgroundColor: AppTheme.cardBg(context),
      side: BorderSide(color: selected ? AppTheme.primaryBlue : AppTheme.border(context)),
      showCheckmark: false,
      onSelected: (_) => onTap(),
    );
  }

  Widget _dateDropdownChip(
    BuildContext context, {
    required String label,
    required bool isActive,
    required bool isOpen,
    required VoidCallback onTap,
  }) {
    final highlighted = isActive || isOpen;
    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isActive ? Colors.white : AppTheme.textPrimary(context),
            ),
          ),
          const SizedBox(width: 2),
          AnimatedRotation(
            turns: isOpen ? 0.5 : 0.0,
            duration: const Duration(milliseconds: 180),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: isActive ? Colors.white : AppTheme.textSecondary(context),
            ),
          ),
        ],
      ),
      selected: isActive,
      selectedColor: AppTheme.primaryBlue,
      backgroundColor: AppTheme.cardBg(context),
      side: BorderSide(color: highlighted ? AppTheme.primaryBlue : AppTheme.border(context)),
      showCheckmark: false,
      onSelected: (_) => onTap(),
    );
  }

  Widget _kpiBadge(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          text,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      );
}

class _HoverableQuotaCard extends StatefulWidget {
  final String sender;
  final int count;
  final int dailyCap;
  final bool isAllDays;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _HoverableQuotaCard({
    required this.sender,
    required this.count,
    required this.dailyCap,
    required this.isAllDays,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_HoverableQuotaCard> createState() => _HoverableQuotaCardState();
}

class _HoverableQuotaCardState extends State<_HoverableQuotaCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final progress = (widget.count / widget.dailyCap).clamp(0.0, 1.0);
    final limitReached = !widget.isAllDays && widget.count >= widget.dailyCap;
    final active = _hovered || widget.selected;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _hovered = true),
          onTapUp: (_) {
            setState(() => _hovered = false);
            widget.onTap();
          },
          onTapCancel: () => setState(() => _hovered = false),
          child: AnimatedScale(
            scale: active ? 1.015 : 1.0,
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: active
                      ? widget.color.withValues(alpha: 0.65)
                      : (limitReached
                          ? AppTheme.errorRed.withValues(alpha: 0.35)
                          : AppTheme.border(context)),
                  width: active ? 1.5 : 1,
                ),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: widget.color.withValues(alpha: 0.14),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [widget.color, widget.color.withValues(alpha: 0.65)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            widget.sender.isNotEmpty ? widget.sender[0].toUpperCase() : '?',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.sender,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                color: AppTheme.textPrimary(context),
                              ),
                              softWrap: true,
                            ),
                            Text(
                              limitReached
                                  ? 'Daily Limit Reached'
                                  : (widget.isAllDays
                                      ? 'Total across saved days'
                                      : '${math.max(0, widget.dailyCap - widget.count)} remaining today'),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                color: limitReached
                                    ? AppTheme.errorRed
                                    : AppTheme.textSecondary(context),
                                fontWeight: limitReached ? FontWeight.w600 : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: widget.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: widget.color.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          widget.isAllDays ? '${widget.count} sent' : '${widget.count} / ${widget.dailyCap}',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: widget.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!widget.isAllDays) ...[
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) => Stack(
                        children: [
                          Container(
                            height: 8,
                            decoration: BoxDecoration(
                              color: widget.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 420),
                            curve: Curves.easeOutCubic,
                            height: 8,
                            width: constraints.maxWidth * progress,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [widget.color, widget.color.withValues(alpha: 0.72)],
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CapacityRingPainter extends CustomPainter {
  final double progress;
  const _CapacityRingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 10) / 2;
    const stroke = 6.5;

    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;

    final fillPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;

    canvas.drawCircle(center, radius, trackPaint);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      fillPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CapacityRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
