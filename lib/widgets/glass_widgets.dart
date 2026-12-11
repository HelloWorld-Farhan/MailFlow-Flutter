import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:math' show min;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../theme/app_theme.dart';

/// Theme-aware MailFlow logo badge that adapts the inner mark & container for Dark Mode.
class AppLogo extends StatelessWidget {
  final double size;
  final double padding;
  final double borderRadius;

  const AppLogo({
    super.key,
    this.size = 26,
    this.padding = 4,
    this.borderRadius = 10,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      width: size + padding * 2,
      height: size + padding * 2,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.coffeeBean2 : Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: isDark ? AppTheme.blackberryCream : AppTheme.divider,
        ),
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: AppTheme.blackberryCream.withValues(alpha: 0.35),
                  blurRadius: 12,
                ),
              ]
            : null,
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(anim),
            child: child,
          ),
        ),
        child: ClipRRect(
          key: ValueKey(isDark),
          borderRadius: BorderRadius.circular((borderRadius - 4).clamp(4, 24)),
          child: Image.asset(
            isDark ? 'assets/Black-Logo.png' : 'assets/Logo.png',
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }
}

/// Centers content cleanly on tablets/desktops while filling phones edge-to-edge.
class ResponsiveCenter extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;

  const ResponsiveCenter({
    super.key,
    required this.child,
    this.maxWidth = 860,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    Widget content = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }
    return content;
  }
}

/// Translucent frosted-glass surface with backdrop blur and soft border.
class GlassContainer extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;
  final List<BoxShadow>? boxShadow;

  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.blurSigma = 14,
    this.padding,
    this.color,
    this.borderColor,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final isDark = AppTheme.isDark(context);
    final surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? (isDark ? AppTheme.darkCard : Colors.white).withValues(alpha: isDark ? 0.84 : 0.78),
        borderRadius: radius,
        border: Border.all(
          color: borderColor ?? AppTheme.border(context).withValues(alpha: 0.9),
        ),
        boxShadow: boxShadow ??
            [
              BoxShadow(
                color: (isDark ? Colors.black : AppTheme.primaryBlue).withValues(alpha: isDark ? 0.25 : 0.06),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
      ),
      child: child,
    );
    if (blurSigma <= 0) return surface;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: surface,
      ),
    );
  }
}

/// Frosted glass background widget for `AppBar.flexibleSpace` / `SliverAppBar`.
Widget buildGlassAppBarBackground({Color? tint}) {
  return Builder(
    builder: (context) {
      final isDark = AppTheme.isDark(context);
      return ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            color: tint ?? (isDark ? AppTheme.darkBg : Colors.white).withValues(alpha: isDark ? 0.84 : 0.78),
          ),
        ),
      );
    },
  );
}

/// Page route with opaque scaffold backing and fast 120Hz slide + fade transition.
class BlurredPageRoute<T> extends PageRouteBuilder<T> {
  BlurredPageRoute({required WidgetBuilder builder})
      : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 210),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            // Opaque backing prevents the previous route from bleeding through during fade/slide.
            return ColoredBox(
              color: AppTheme.scaffoldBg(context),
              child: RepaintBoundary(
                child: FadeTransition(
                  opacity: curved,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.03, 0),
                      end: Offset.zero,
                    ).animate(curved),
                    child: child,
                  ),
                ),
              ),
            );
          },
        );
}

/// Opens a dialog over a hardware-cached blur + translucent scrim with smooth 120Hz scale + fade.
Future<T?> showBlurredDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: const Duration(milliseconds: 190),
    pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          FadeTransition(
            opacity: curved,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          Center(
            child: RepaintBoundary(
              child: FadeTransition(
                opacity: curved,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
                  child: child,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Opens a bottom sheet over a hardware-cached blur with smooth 120Hz slide + fade.
Future<T?> showBlurredBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, animation, secondaryAnimation) => SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: Colors.transparent,
          child: builder(ctx),
        ),
      ),
    ),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          FadeTransition(
            opacity: curved,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          RepaintBoundary(
            child: FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.08),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Caches pre-initialized loader video controllers so dialogs render frame 0 without a spinner.
class VideoPreloader {
  static final Map<String, VideoPlayerController> _cache = {};
  static final Map<String, Future<VideoPlayerController?>> _pending = {};

  static VideoPlayerController? peek(String assetPath) {
    final c = _cache[assetPath];
    return (c != null && c.value.isInitialized) ? c : null;
  }

  static Future<VideoPlayerController?> obtain(String assetPath) {
    final existing = peek(assetPath);
    if (existing != null) return Future.value(existing);
    return _pending.putIfAbsent(assetPath, () async {
      if (kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
        return null;
      }
      try {
        final ctrl = VideoPlayerController.asset(
          assetPath,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
        await ctrl.initialize();
        await ctrl.setLooping(true);
        await ctrl.setVolume(0.0);
        _cache[assetPath] = ctrl;
        return ctrl;
      } catch (_) {
        _pending.remove(assetPath);
        return null;
      }
    });
  }

  static void warmAll() {
    unawaited(obtain('assets/scheduling_loader.mp4'));
    unawaited(obtain('assets/feedback_loader.mp4'));
  }
}

/// Blurred modal dialog showing a looping local asset video while an async task runs.
class VideoProgressDialog extends StatefulWidget {
  final String assetPath;
  final String title;
  final String subtitle;
  final Future<void> Function() task;
  final ValueChanged<Object> onError;
  final VideoPlayerController? preloadedController;

  const VideoProgressDialog({
    super.key,
    required this.assetPath,
    required this.title,
    required this.subtitle,
    required this.task,
    required this.onError,
    this.preloadedController,
  });

  static Future<bool?> show({
    required BuildContext context,
    required String assetPath,
    required String title,
    required String subtitle,
    required Future<void> Function() task,
    required ValueChanged<Object> onError,
    VideoPlayerController? preloadedController,
  }) {
    return showBlurredDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VideoProgressDialog(
        assetPath: assetPath,
        title: title,
        subtitle: subtitle,
        task: task,
        onError: onError,
        preloadedController: preloadedController,
      ),
    );
  }

  @override
  State<VideoProgressDialog> createState() => _VideoProgressDialogState();
}

class _VideoProgressDialogState extends State<VideoProgressDialog> {
  VideoPlayerController? _controller;
  bool _ownsController = false;
  bool _videoReady = false;

  @override
  void initState() {
    super.initState();
    final pre = (widget.preloadedController?.value.isInitialized == true)
        ? widget.preloadedController
        : VideoPreloader.peek(widget.assetPath);
    if (pre != null && pre.value.isInitialized) {
      _controller = pre;
      _ownsController = false;
      _videoReady = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _controller == null) return;
        _controller!.seekTo(Duration.zero).then((_) {
          if (mounted) _controller?.play();
        });
      });
    } else {
      _initVideo();
    }
    _runTask();
  }

  Future<void> _initVideo() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) return;
    try {
      final pre = widget.preloadedController;
      VideoPlayerController? ctrl;
      if (pre != null) {
        ctrl = pre;
        _ownsController = false;
        if (!ctrl.value.isInitialized) {
          await ctrl.initialize();
        }
      } else {
        ctrl = await VideoPreloader.obtain(widget.assetPath);
        _ownsController = false;
      }
      if (ctrl == null) return;
      _controller = ctrl;
      await ctrl.setLooping(true);
      await ctrl.setVolume(0.0);
      if (ctrl.value.position > Duration.zero) {
        await ctrl.seekTo(Duration.zero);
      }
      if (!mounted) return;
      setState(() => _videoReady = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _controller == null) return;
        _controller!.play();
      });
    } catch (_) {}
  }

  Future<void> _runTask() async {
    try {
      await widget.task();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      widget.onError(e);
      if (mounted) Navigator.of(context).pop(false);
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller?.dispose();
    } else {
      _controller?.pause();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
    return PopScope(
      canPop: false,
      child: Center(
        child: Container(
          width: min(MediaQuery.of(context).size.width * 0.86, 360.0),
          margin: const EdgeInsets.symmetric(horizontal: 20),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.border(context)),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.18),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 170,
                    width: double.infinity,
                    color: AppTheme.surfaceBg(context),
                    child: _videoReady && _controller != null
                        ? FittedBox(
                            fit: BoxFit.cover,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              width: _controller!.value.size.width > 0
                                  ? _controller!.value.size.width
                                  : 320,
                              height: _controller!.value.size.height > 0
                                  ? _controller!.value.size.height
                                  : 180,
                              child: VideoPlayer(_controller!),
                            ),
                          )
                        : Center(
                            child: CircularProgressIndicator(color: accent, strokeWidth: 2.5),
                          ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppTheme.textSecondary(context),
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

/// Result returned by [showModernCalendarDialog].
class CalendarFilterResult {
  final DateTime? date;
  final bool cleared;
  const CalendarFilterResult({this.date, this.cleared = false});

  String get formattedDmy {
    if (date == null) return '';
    final d = date!;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }
}

/// Opens a modern, theme-matched calendar popup over a blurred backdrop to pick or clear a filter/schedule date.
Future<CalendarFilterResult?> showModernCalendarDialog({
  required BuildContext context,
  DateTime? initialDate,
  Set<String> highlightedDmyDates = const {},
  String title = 'Filter by Date',
  bool allowPastDates = true,
  bool allowWeekend = true,
  bool showClearButton = true,
}) {
  return showBlurredDialog<CalendarFilterResult>(
    context: context,
    builder: (_) => _ModernCalendarDialog(
      initialDate: initialDate,
      highlightedDmyDates: highlightedDmyDates,
      title: title,
      allowPastDates: allowPastDates,
      allowWeekend: allowWeekend,
      showClearButton: showClearButton,
    ),
  );
}

class _ModernCalendarDialog extends StatefulWidget {
  final DateTime? initialDate;
  final Set<String> highlightedDmyDates;
  final String title;
  final bool allowPastDates;
  final bool allowWeekend;
  final bool showClearButton;

  const _ModernCalendarDialog({
    this.initialDate,
    required this.highlightedDmyDates,
    required this.title,
    this.allowPastDates = true,
    this.allowWeekend = true,
    this.showClearButton = true,
  });

  @override
  State<_ModernCalendarDialog> createState() => _ModernCalendarDialogState();
}

class _ModernCalendarDialogState extends State<_ModernCalendarDialog> {
  static const List<String> _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const List<String> _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const List<String> _fullWeekdays = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
  ];

  late DateTime _displayedMonth;
  late DateTime _selectedDate;
  int _monthDirection = 1;

  bool _isDateBlocked(DateTime d, DateTime today) {
    if (!widget.allowPastDates && d.isBefore(today)) return true;
    if (!widget.allowWeekend && (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday)) {
      return true;
    }
    return false;
  }

  DateTime _nearestAllowedDate(DateTime seed, DateTime today) {
    var d = DateTime(seed.year, seed.month, seed.day);
    if (!widget.allowPastDates && d.isBefore(today)) d = today;
    for (int i = 0; i < 14; i++) {
      if (!_isDateBlocked(d, today)) return d;
      d = d.add(const Duration(days: 1));
    }
    return d;
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final seed = widget.initialDate ?? today;
    _selectedDate = _nearestAllowedDate(seed, today);
    _displayedMonth = DateTime(_selectedDate.year, _selectedDate.month);
  }

  String _toDmy(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _changeMonth(int delta) {
    setState(() {
      _monthDirection = delta >= 0 ? 1 : -1;
      _displayedMonth = DateTime(_displayedMonth.year, _displayedMonth.month + delta);
    });
  }

  void _jumpToDate(DateTime d) {
    final normalized = DateTime(d.year, d.month, d.day);
    setState(() {
      _monthDirection = normalized.isBefore(_displayedMonth) ? -1 : 1;
      _selectedDate = normalized;
      _displayedMonth = DateTime(normalized.year, normalized.month);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = isDark ? AppTheme.lightBlue : AppTheme.primaryBlue;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    final firstOfMonth = DateTime(_displayedMonth.year, _displayedMonth.month, 1);
    final leadingEmpty = (firstOfMonth.weekday - 1) % 7;
    final daysInMonth = DateTime(_displayedMonth.year, _displayedMonth.month + 1, 0).day;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: AppTheme.cardBg(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: AppTheme.border(context)),
      ),
      elevation: 10,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: accent.withValues(alpha: 0.25)),
                    ),
                    child: Icon(Icons.calendar_month_rounded, color: accent, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_toDmy(_selectedDate)} • ${_fullWeekdays[_selectedDate.weekday - 1]}',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: AppTheme.textSecondary(context),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Quick Chips
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!_isDateBlocked(today, today))
                          _QuickDateChip(
                            label: 'Today (${_weekdays[today.weekday - 1]})',
                            selected: _isSameDay(_selectedDate, today),
                            accent: accent,
                            onTap: () => _jumpToDate(today),
                          ),
                        if (widget.allowPastDates) ...[
                          const SizedBox(width: 8),
                          _QuickDateChip(
                            label: 'Yesterday',
                            selected: _isSameDay(_selectedDate, yesterday),
                            accent: accent,
                            onTap: () => _jumpToDate(yesterday),
                          ),
                        ] else ...[
                          if (!_isDateBlocked(today, today)) const SizedBox(width: 8),
                          Builder(builder: (_) {
                            final nextDay = _nearestAllowedDate(today.add(const Duration(days: 1)), today);
                            return _QuickDateChip(
                              label: _isSameDay(nextDay, today.add(const Duration(days: 1)))
                                  ? 'Tomorrow (${_weekdays[nextDay.weekday - 1]})'
                                  : _fullWeekdays[nextDay.weekday - 1],
                              selected: _isSameDay(_selectedDate, nextDay),
                              accent: accent,
                              onTap: () => _jumpToDate(nextDay),
                            );
                          }),
                        ],
                      ],
                    ),
                    if (widget.showClearButton)
                      _QuickDateChip(
                        label: 'All Dates',
                        selected: false,
                        accent: accent,
                        onTap: () => Navigator.pop(context, const CalendarFilterResult(cleared: true)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Month Switcher
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceBg(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border(context)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left_rounded, size: 22),
                      color: AppTheme.textPrimary(context),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                      onPressed: () => _changeMonth(-1),
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: Offset(_monthDirection * 0.08, 0),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: Text(
                          '${_monthNames[_displayedMonth.month - 1]} ${_displayedMonth.year}',
                          key: ValueKey('${_displayedMonth.year}-${_displayedMonth.month}'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right_rounded, size: 22),
                      color: AppTheme.textPrimary(context),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                      onPressed: () => _changeMonth(1),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Weekday Header
              Row(
                children: List.generate(7, (idx) {
                  final isWeekend = idx >= 5;
                  return Expanded(
                    child: Center(
                      child: Text(
                        _weekdays[idx],
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isWeekend
                              ? accent.withValues(alpha: 0.85)
                              : AppTheme.textSecondary(context),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              // Animated Calendar Grid (fixed 6-row height + horizontal/vertical swipe to change month)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragEnd: (details) {
                  final vx = details.primaryVelocity ?? 0;
                  if (vx < -180) {
                    _changeMonth(1);
                  } else if (vx > 180) {
                    _changeMonth(-1);
                  }
                },
                onVerticalDragEnd: (details) {
                  final vy = details.primaryVelocity ?? 0;
                  if (vy < -180) {
                    _changeMonth(1);
                  } else if (vy > 180) {
                    _changeMonth(-1);
                  }
                },
                child: SizedBox(
                  height: 252,
                  child: RepaintBoundary(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 170),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: child,
                      ),
                      child: GridView.builder(
                        key: ValueKey('grid-${_displayedMonth.year}-${_displayedMonth.month}'),
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: 42,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4,
                          childAspectRatio: 1.18,
                        ),
                        itemBuilder: (context, index) {
                    final dayNum = index - leadingEmpty + 1;
                    if (dayNum < 1 || dayNum > daysInMonth) {
                      return const SizedBox.shrink();
                    }
                    final cellDate = DateTime(_displayedMonth.year, _displayedMonth.month, dayNum);
                    final isBlocked = _isDateBlocked(cellDate, today);
                    final isSelected = !isBlocked && _isSameDay(cellDate, _selectedDate);
                    final isToday = _isSameDay(cellDate, today);
                    final hasData = widget.highlightedDmyDates.contains(_toDmy(cellDate));

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: isBlocked ? null : () => setState(() => _selectedDate = cellDate),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: isSelected
                              ? const LinearGradient(
                                  colors: [AppTheme.primaryBlue, AppTheme.accentBlue],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                )
                              : null,
                          color: isSelected
                              ? null
                              : (isToday
                                  ? accent.withValues(alpha: isDark ? 0.16 : 0.10)
                                  : Colors.transparent),
                          borderRadius: BorderRadius.circular(12),
                          border: isToday && !isSelected
                              ? Border.all(color: accent.withValues(alpha: 0.55), width: 1.2)
                              : null,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$dayNum',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                fontWeight: isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                                decoration: isBlocked ? TextDecoration.lineThrough : null,
                                color: isSelected
                                    ? Colors.white
                                    : (isBlocked
                                        ? AppTheme.textSecondary(context).withValues(alpha: 0.35)
                                        : AppTheme.textPrimary(context)),
                              ),
                            ),
                            if (hasData)
                              Container(
                                margin: const EdgeInsets.only(top: 2),
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isSelected ? Colors.white : accent,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              ),
              ),
              ),
              const SizedBox(height: 16),
              // Actions
              Row(
                children: [
                  if (widget.showClearButton)
                    TextButton(
                      onPressed: () => Navigator.pop(context, const CalendarFilterResult(cleared: true)),
                      child: Text(
                        'Clear',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary(context),
                        ),
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context, CalendarFilterResult(date: _selectedDate)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text(
                      'Apply',
                      style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickDateChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _QuickDateChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.16) : AppTheme.surfaceBg(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.6) : AppTheme.border(context),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? accent : AppTheme.textSecondary(context),
          ),
        ),
      ),
    );
  }
}

/// Parses comma-separated file paths/names into clean basenames.
List<String> parseAttachedFileNames(String rawName) {
  return rawName
      .split(',')
      .map((p) => p.split(RegExp(r'[\\/]')).last.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

/// Opens a fast blurred popup listing all attached files cleanly without overflow.
Future<void> showAttachedFilesDialog(BuildContext context, String rawName) {
  final files = parseAttachedFileNames(rawName);
  final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
  return showBlurredDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: AppTheme.cardBg(ctx),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: AppTheme.border(ctx)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 400,
          maxHeight: MediaQuery.of(ctx).size.height * 0.65,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.folder_copy_rounded, size: 19, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Attached Files (${files.length})',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: AppTheme.textPrimary(ctx),
                          ),
                        ),
                        Text(
                          'All files included in this schedule',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            color: AppTheme.textSecondary(ctx),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppTheme.border(ctx)),
            Flexible(
              child: RepaintBoundary(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.all(14),
                  itemCount: files.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final name = files[idx];
                    final ext = name.contains('.') ? name.split('.').last.toUpperCase() : 'FILE';
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceBg(ctx),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border(ctx)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              ext,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              name,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary(ctx),
                              ),
                            ),
                          ),
                          Text(
                            '#${idx + 1}',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary(ctx),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
