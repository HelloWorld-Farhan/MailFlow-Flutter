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
    final isGlass = AppTheme.isLiquidGlass(context);
    final accent = AppTheme.accent(context);
    final glassAlpha = AppTheme.glassOpacity(context);
    final configuredBlur = AppTheme.blurSigma(context);
    final effectiveBlur = isGlass ? configuredBlur : blurSigma;
    final baseColor = color ??
        (isGlass
            ? (isDark ? AppTheme.darkCard : Colors.white).withValues(alpha: glassAlpha)
            : (isDark ? AppTheme.darkCard : Colors.white).withValues(alpha: isDark ? 0.84 : 0.78));
    final surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: isGlass ? null : baseColor,
        gradient: isGlass
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  (isDark ? Colors.white.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.84)),
                  baseColor,
                  accent.withValues(alpha: isDark ? 0.08 : 0.05),
                ],
              )
            : null,
        borderRadius: radius,
        border: Border.all(
          color: borderColor ??
              (isGlass
                  ? (isDark ? Colors.white.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.82))
                  : AppTheme.border(context).withValues(alpha: 0.9)),
          width: isGlass ? 1.15 : 1.0,
        ),
        boxShadow: boxShadow ??
            [
              BoxShadow(
                color: (isDark ? Colors.black : accent).withValues(alpha: isDark ? 0.28 : (isGlass ? 0.12 : 0.06)),
                blurRadius: isGlass ? 22 : 18,
                offset: const Offset(0, 6),
              ),
            ],
      ),
      child: child,
    );
    if (effectiveBlur <= 0) return surface;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: effectiveBlur, sigmaY: effectiveBlur),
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

/// Page route with opaque scaffold backing, blur-in, and smooth slide + fade transition.
class BlurredPageRoute<T> extends PageRouteBuilder<T> {
  BlurredPageRoute({required WidgetBuilder builder})
      : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 240),
          reverseTransitionDuration: const Duration(milliseconds: 200),
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final sigma = (1.0 - curved.value) * 6.0;
            // Opaque backing prevents the previous route from bleeding through during fade/blur.
            return ColoredBox(
              color: AppTheme.scaffoldBg(context),
              child: FadeTransition(
                opacity: curved,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.03, 0),
                    end: Offset.zero,
                  ).animate(curved),
                  child: sigma > 0.05
                      ? ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                          child: child,
                        )
                      : child,
                ),
              ),
            );
          },
        );
}

/// Opens a dialog over a hardware-composited blur + translucent scrim with fast scale + fade.
Future<T?> showBlurredDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final isGlass = AppTheme.isLiquidGlass(context);
  final targetBlur = isGlass ? AppTheme.blurSigma(context).clamp(4.0, 18.0) : 6.0;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: isGlass ? 0.36 : 0.42),
    transitionDuration: Duration(milliseconds: isGlass ? 260 : 170),
    pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: isGlass ? Curves.easeOutBack : Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final blurVal = targetBlur * curved.value.clamp(0.0, 1.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          FadeTransition(
            opacity: animation,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: blurVal, sigmaY: blurVal),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          Center(
            child: FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: isGlass ? 0.90 : 0.94, end: 1.0).animate(curved),
                child: isGlass
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: targetBlur, sigmaY: targetBlur),
                          child: child,
                        ),
                      )
                    : child,
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Opens a bottom sheet over a hardware-composited blur with smooth slide + fade.
Future<T?> showBlurredBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final isGlass = AppTheme.isLiquidGlass(context);
  final targetBlur = isGlass ? AppTheme.blurSigma(context).clamp(4.0, 18.0) : 6.0;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: Duration(milliseconds: isGlass ? 260 : 210),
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
                  filter: ImageFilter.blur(sigmaX: targetBlur, sigmaY: targetBlur),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.12),
                end: Offset.zero,
              ).animate(curved),
              child: child,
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
    final accent = AppTheme.accent(context);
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
