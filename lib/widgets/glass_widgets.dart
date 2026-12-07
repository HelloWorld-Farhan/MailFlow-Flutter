import 'dart:io';
import 'dart:math' show min;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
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

const Curve _framerCurve = Cubic(0.22, 1.0, 0.36, 1.0);
const Curve _framerReverseCurve = Cubic(0.4, 0.0, 1.0, 1.0);

/// Page route with opaque scaffold backing, staged blur-resolve, and Framer slide + scale + fade.
class BlurredPageRoute<T> extends PageRouteBuilder<T> {
  BlurredPageRoute({required WidgetBuilder builder})
      : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 290),
          reverseTransitionDuration: const Duration(milliseconds: 210),
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: _framerCurve,
              reverseCurve: _framerReverseCurve,
            );
            final blurResolve = CurvedAnimation(
              parent: animation,
              curve: const Interval(0.08, 0.85, curve: Curves.easeOutCubic),
              reverseCurve: Curves.easeInCubic,
            );
            final sigma = (1.0 - blurResolve.value) * 7.0;
            // Opaque backing prevents the previous route from bleeding through during fade/blur.
            return ColoredBox(
              color: AppTheme.scaffoldBg(context),
              child: RepaintBoundary(
                child: FadeTransition(
                  opacity: curved,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.04, 0),
                      end: Offset.zero,
                    ).animate(curved),
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.985, end: 1.0).animate(curved),
                      child: sigma > 0.1
                          ? ImageFiltered(
                              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                              child: child,
                            )
                          : child,
                    ),
                  ),
                ),
              ),
            );
          },
        );
}

/// Opens a dialog with staged backdrop blur first, followed by smooth Framer scale + slide + fade.
Future<T?> showBlurredDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final blurCurve = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
        reverseCurve: Curves.easeInCubic,
      );
      final cardCurve = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.18, 1.0, curve: _framerCurve),
        reverseCurve: const Interval(0.0, 0.85, curve: _framerReverseCurve),
      );
      final sigma = (blurCurve.value * 8.0).clamp(0.0, 8.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: RepaintBoundary(
              child: sigma > 0.1
                  ? BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.44 * blurCurve.value),
                      ),
                    )
                  : Container(
                      color: Colors.black.withValues(alpha: 0.44 * blurCurve.value),
                    ),
            ),
          ),
          Center(
            child: FadeTransition(
              opacity: cardCurve,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(cardCurve),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.93, end: 1.0).animate(cardCurve),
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

/// Opens a bottom sheet with staged backdrop blur first, followed by smooth Framer slide + scale + fade.
Future<T?> showBlurredBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 290),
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
      final blurCurve = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
        reverseCurve: Curves.easeInCubic,
      );
      final sheetCurve = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.16, 1.0, curve: _framerCurve),
        reverseCurve: const Interval(0.0, 0.85, curve: _framerReverseCurve),
      );
      final sigma = (blurCurve.value * 8.0).clamp(0.0, 8.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: RepaintBoundary(
              child: sigma > 0.1
                  ? BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.46 * blurCurve.value),
                      ),
                    )
                  : Container(
                      color: Colors.black.withValues(alpha: 0.46 * blurCurve.value),
                    ),
            ),
          ),
          FadeTransition(
            opacity: sheetCurve,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.09),
                end: Offset.zero,
              ).animate(sheetCurve),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.97, end: 1.0).animate(sheetCurve),
                child: child,
              ),
            ),
          ),
        ],
      );
    },
  );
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
    _initVideo();
    _runTask();
  }

  Future<void> _initVideo() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) return;
    try {
      final pre = widget.preloadedController;
      VideoPlayerController ctrl;
      if (pre != null) {
        ctrl = pre;
        _ownsController = false;
      } else {
        ctrl = VideoPlayerController.asset(
          widget.assetPath,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
        _ownsController = true;
      }
      _controller = ctrl;
      if (!ctrl.value.isInitialized) {
        await ctrl.initialize();
      }
      await ctrl.setLooping(true);
      await ctrl.setVolume(0.0);
      if (ctrl.value.position > Duration.zero) {
        await ctrl.seekTo(Duration.zero);
      }
      if (!mounted) return;
      setState(() => _videoReady = true);
      // Start playback after VideoPlayer mounts its texture surface so Android never stalls on frame 0.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _controller == null) return;
        _controller!.play();
      });
      await ctrl.play();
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
                              width: _controller!.value.size.width,
                              height: _controller!.value.size.height,
                              child: VideoPlayer(_controller!),
                            ),
                          ).animate().fade(duration: 180.ms)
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

/// Opens a modern, theme-matched calendar popup over a blurred backdrop to pick or clear a filter date.
Future<CalendarFilterResult?> showModernCalendarDialog({
  required BuildContext context,
  DateTime? initialDate,
  Set<String> highlightedDmyDates = const {},
  String title = 'Filter by Date',
}) {
  return showBlurredDialog<CalendarFilterResult>(
    context: context,
    builder: (_) => _ModernCalendarDialog(
      initialDate: initialDate,
      highlightedDmyDates: highlightedDmyDates,
      title: title,
    ),
  );
}

class _ModernCalendarDialog extends StatefulWidget {
  final DateTime? initialDate;
  final Set<String> highlightedDmyDates;
  final String title;

  const _ModernCalendarDialog({
    this.initialDate,
    required this.highlightedDmyDates,
    required this.title,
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

  late DateTime _displayedMonth;
  late DateTime _selectedDate;
  int _monthDirection = 1;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final seed = widget.initialDate ?? DateTime(now.year, now.month, now.day);
    _selectedDate = DateTime(seed.year, seed.month, seed.day);
    _displayedMonth = DateTime(seed.year, seed.month);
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
    final totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;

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
                          'Selected: ${_toDmy(_selectedDate)}',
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
                        _QuickDateChip(
                          label: 'Today',
                          selected: _isSameDay(_selectedDate, today),
                          accent: accent,
                          onTap: () => _jumpToDate(today),
                        ),
                        const SizedBox(width: 8),
                        _QuickDateChip(
                          label: 'Yesterday',
                          selected: _isSameDay(_selectedDate, yesterday),
                          accent: accent,
                          onTap: () => _jumpToDate(yesterday),
                        ),
                      ],
                    ),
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
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: _framerCurve,
                        switchOutCurve: _framerReverseCurve,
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
              // Animated Calendar Grid
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 230),
                switchInCurve: _framerCurve,
                switchOutCurve: _framerReverseCurve,
                transitionBuilder: (child, anim) => AnimatedBuilder(
                  animation: anim,
                  child: child,
                  builder: (context, c) {
                    final sigma = (1.0 - anim.value) * 3.5;
                    final faded = FadeTransition(opacity: anim, child: c);
                    if (sigma <= 0.1) return faded;
                    return ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                      child: faded,
                    );
                  },
                ),
                child: GridView.builder(
                  key: ValueKey('grid-${_displayedMonth.year}-${_displayedMonth.month}'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: totalCells,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 4,
                    childAspectRatio: 1.0,
                  ),
                  itemBuilder: (context, index) {
                    final dayNum = index - leadingEmpty + 1;
                    if (dayNum < 1 || dayNum > daysInMonth) {
                      return const SizedBox.shrink();
                    }
                    final cellDate = DateTime(_displayedMonth.year, _displayedMonth.month, dayNum);
                    final isSelected = _isSameDay(cellDate, _selectedDate);
                    final isToday = _isSameDay(cellDate, today);
                    final hasData = widget.highlightedDmyDates.contains(_toDmy(cellDate));

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _selectedDate = cellDate),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: _framerCurve,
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
                                color: isSelected
                                    ? Colors.white
                                    : AppTheme.textPrimary(context),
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
              const SizedBox(height: 16),
              // Actions
              Row(
                children: [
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
