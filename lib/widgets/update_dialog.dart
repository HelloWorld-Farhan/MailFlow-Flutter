import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import 'glass_widgets.dart';

class UpdateDialog extends StatefulWidget {
  final UpdateCheckResult? initialResult;
  const UpdateDialog({super.key, this.initialResult});

  static Future<void> show(BuildContext context, {UpdateCheckResult? initialResult}) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'UpdateDialog',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (context, anim1, anim2) {
        return UpdateDialog(initialResult: initialResult);
      },
      transitionBuilder: (context, anim1, anim2, child) {
        final blurCurve = CurvedAnimation(
          parent: anim1,
          curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
          reverseCurve: Curves.easeInCubic,
        );
        final cardCurve = CurvedAnimation(
          parent: anim1,
          curve: const Interval(0.18, 1.0, curve: Cubic(0.22, 1.0, 0.36, 1.0)),
          reverseCurve: const Interval(0.0, 0.85, curve: Curves.easeInCubic),
        );
        final blur = (blurCurve.value * 9.0).clamp(0.0, 9.0);
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: RepaintBoundary(
                  child: blur > 0.1
                      ? BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.32 * blurCurve.value),
                          ),
                        )
                      : Container(
                          color: Colors.black.withValues(alpha: 0.32 * blurCurve.value),
                        ),
                ),
              ),
            ),
            FadeTransition(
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
          ],
        );
      },
    );
  }

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();

  static String formatReleaseNotesHtml(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final out = StringBuffer();
    bool inList = false;

    String escapeHtml(String s) => s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');

    String inlineFormat(String s) {
      var t = escapeHtml(s);
      // Remove any GitHub URLs or repo references while preserving user-facing text.
      t = t.replaceAll(RegExp(r'https?://github\.com/[^\s<)]+', caseSensitive: false), '');
      t = t.replaceAll(RegExp(r'HelloWorld-Farhan/[^\s<)]+', caseSensitive: false), '');
      t = t.replaceAll(RegExp(r'\b[a-f0-9]{7,40}\b'), '');
      t = t.replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<strong>${m.group(1)}</strong>');
      t = t.replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => '<code>${m.group(1)}</code>');
      return t.trim();
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        if (inList) {
          out.write('</ul>');
          inList = false;
        }
        continue;
      }
      final lower = line.toLowerCase();
      if (lower.contains('full changelog') ||
          lower.contains('github.com') ||
          lower.contains('helloworld-farhan')) {
        continue;
      }
      if (line.startsWith('<') && line.endsWith('>')) {
        if (inList) {
          out.write('</ul>');
          inList = false;
        }
        out.write(line);
        continue;
      }
      if (line.startsWith('### ') || line.startsWith('## ') || line.startsWith('# ')) {
        if (inList) {
          out.write('</ul>');
          inList = false;
        }
        final heading = inlineFormat(line.replaceFirst(RegExp(r'^#+\s*'), ''));
        if (heading.isNotEmpty) out.write('<p><strong>$heading</strong></p>');
        continue;
      }
      if (line.startsWith('- ') || line.startsWith('* ') || line.startsWith('• ')) {
        if (!inList) {
          out.write('<ul style="margin:4px 0;padding-left:18px;">');
          inList = true;
        }
        final item = inlineFormat(line.substring(2));
        if (item.isNotEmpty) out.write('<li style="margin-bottom:4px;">$item</li>');
        continue;
      }
      if (inList) {
        out.write('</ul>');
        inList = false;
      }
      final formatted = inlineFormat(line);
      if (formatted.isNotEmpty) out.write('<p style="margin:0 0 6px 0;">$formatted</p>');
    }
    if (inList) out.write('</ul>');
    final html = out.toString().trim();
    return html.isEmpty ? '<p>Performance improvements, stability enhancements, and bug fixes.</p>' : html;
  }
}

enum _UpdateState { checking, upToDate, available, downloading, installing, error }

class _UpdateDialogState extends State<UpdateDialog> {
  _UpdateState _state = _UpdateState.checking;
  UpdateCheckResult? _checkResult;
  double _downloadProgress = 0.0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  double _bytesPerSecond = 0.0;
  int? _etaSeconds;
  bool _wasDownloadError = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    UpdateService.downloadNotifier.addListener(_syncFromService);
    final activeDl = UpdateService.downloadNotifier.value;
    final preset = widget.initialResult;
    if (activeDl.status == UpdateDownloadStatus.downloading ||
        activeDl.status == UpdateDownloadStatus.installing) {
      _checkResult = preset;
      _syncFromService();
    } else if (preset != null && preset.latestRelease != null) {
      _checkResult = preset;
      _state = preset.hasUpdate ? _UpdateState.available : _UpdateState.upToDate;
    } else {
      _runCheck();
    }
  }

  @override
  void dispose() {
    UpdateService.downloadNotifier.removeListener(_syncFromService);
    super.dispose();
  }

  void _syncFromService() {
    if (!mounted) return;
    final dl = UpdateService.downloadNotifier.value;
    setState(() {
      switch (dl.status) {
        case UpdateDownloadStatus.idle:
          break;
        case UpdateDownloadStatus.downloading:
          _state = _UpdateState.downloading;
          _wasDownloadError = false;
          _downloadProgress = dl.progress;
          _receivedBytes = dl.receivedBytes;
          _totalBytes = dl.totalBytes;
          _bytesPerSecond = dl.bytesPerSecond;
          _etaSeconds = dl.etaSeconds;
        case UpdateDownloadStatus.installing:
          _state = _UpdateState.installing;
          _wasDownloadError = false;
          _downloadProgress = 1.0;
          _receivedBytes = dl.receivedBytes;
          _totalBytes = dl.totalBytes;
        case UpdateDownloadStatus.error:
          _state = _UpdateState.error;
          _wasDownloadError = true;
          _errorMessage = dl.errorMessage ?? 'Update download failed.';
      }
    });
  }

  Future<void> _runCheck({bool forceRefresh = true}) async {
    setState(() {
      _state = _UpdateState.checking;
      _wasDownloadError = false;
      _errorMessage = null;
    });

    final result = await UpdateService.checkForUpdates(forceRefresh: forceRefresh);
    if (!mounted) return;

    setState(() {
      _checkResult = result;
      if (result.errorMessage != null) {
        _state = _UpdateState.error;
        _errorMessage = result.errorMessage;
      } else if (result.hasUpdate && result.latestRelease != null) {
        _state = _UpdateState.available;
      } else {
        _state = _UpdateState.upToDate;
      }
    });
  }

  Future<void> _startDownload() async {
    final release = _checkResult?.latestRelease;
    final downloadUrl = release?.platformDownloadUrl;
    if (downloadUrl == null) {
      setState(() {
        _state = _UpdateState.error;
        _errorMessage = 'Download link is not available for this platform.';
      });
      return;
    }
    await UpdateService.startUpdateDownload(
      downloadUrl: downloadUrl,
      version: release?.version ?? 'New',
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: MediaQuery.of(context).size.width * 0.88,
        constraints: const BoxConstraints(maxWidth: 368, maxHeight: 490),
        margin: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context).withValues(alpha: AppTheme.isDark(context) ? 0.92 : 0.86),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: (AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue).withValues(alpha: 0.24),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryBlue.withValues(alpha: 0.14),
              blurRadius: 36,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(),
                const SizedBox(height: 20),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: _buildBody(),
                  ),
                ),
                const SizedBox(height: 20),
                _buildActions(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const AppLogo(size: 32, padding: 6, borderRadius: 14),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Software Update',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Current: v${_checkResult?.currentVersion ?? "1.0.0"}',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary(context),
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(context)),
          splashRadius: 20,
        ),
      ],
    );
  }

  Widget _buildBody() {
    switch (_state) {
      case _UpdateState.checking:
        return Column(
          children: [
            const SizedBox(height: 30),
            const SizedBox(
              width: 44,
              height: 44,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation(AppTheme.primaryBlue),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Checking server for updates...',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                color: AppTheme.textMid,
              ),
            ),
            const SizedBox(height: 30),
          ],
        );

      case _UpdateState.upToDate:
        return Column(
          children: [
            const SizedBox(height: 16),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 36),
            ).animate().scale(curve: Curves.easeOutBack, duration: 400.ms),
            const SizedBox(height: 16),
            const Text(
              'You’re Up to Date!',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'MailFlow v${_checkResult?.currentVersion ?? "1.0.0"} is currently the latest version available.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: AppTheme.textMid,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
          ],
        );

      case _UpdateState.available:
        final release = _checkResult!.latestRelease!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withOpacity(0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.15)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.rocket_launch_rounded, color: AppTheme.primaryBlue, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'New Version Available: v${release.version}',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary(context),
                          ),
                        ),
                        if (release.platformAssetSize > 0)
                          Text(
                            'Download size: ${_formatBytes(release.platformAssetSize)}',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: AppTheme.textMid,
                            ),
                          ),
                        if (release.platformDownloadUrl == null)
                          const Text(
                            'Download this release from the server on this device.',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: AppTheme.textMid,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'What’s Changed',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.surfaceBg(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border(context)),
              ),
              child: HtmlWidget(
                UpdateDialog.formatReleaseNotesHtml(release.body),
                textStyle: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  color: AppTheme.textPrimary(context),
                  height: 1.45,
                ),
              ),
            ),
          ],
        );

      case _UpdateState.downloading:
        final pct = (_downloadProgress * 100).toInt();
        return Column(
          children: [
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    ClipRect(
                      child: const Icon(Icons.arrow_downward_rounded, size: 17, color: AppTheme.primaryBlue)
                          .animate(onPlay: (c) => c.repeat())
                          .fadeIn(duration: 160.ms, curve: Curves.easeOut)
                          .moveY(begin: -8, end: 8, duration: 760.ms, curve: Curves.easeInOut)
                          .fadeOut(delay: 580.ms, duration: 180.ms),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Downloading update...',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                  ],
                ),
                Text(
                  '$pct%',
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: _downloadProgress > 0 ? _downloadProgress : null,
                minHeight: 10,
                backgroundColor: AppTheme.border(context),
                valueColor: const AlwaysStoppedAnimation(AppTheme.primaryBlue),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
                Text(
                  () {
                    final speedStr = _bytesPerSecond >= 1024 * 1024
                        ? '${(_bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s'
                        : (_bytesPerSecond >= 1024
                            ? '${(_bytesPerSecond / 1024).toStringAsFixed(0)} KB/s'
                            : 'Starting...');
                    final eta = _etaSeconds;
                    if (eta == null || eta <= 0) return speedStr;
                    final etaStr = eta >= 60 ? '${eta ~/ 60}m ${eta % 60}s left' : '${eta}s left';
                    return '$speedStr • $etaStr';
                  }(),
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        );

      case _UpdateState.installing:
        return Column(
          children: [
            const SizedBox(height: 20),
            const SizedBox(
              width: 44,
              height: 44,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation(AppTheme.primaryBlue),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Launching package installer...',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Please follow on-screen prompt to complete update.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: AppTheme.textSecondary(context),
              ),
            ),
            const SizedBox(height: 20),
          ],
        );

      case _UpdateState.error:
        return Column(
          children: [
            const SizedBox(height: 16),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.error_outline_rounded, color: Colors.red, size: 32),
            ),
            const SizedBox(height: 14),
            Text(
              _wasDownloadError ? 'Download Failed' : 'Update Check Failed',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage ?? 'An unexpected error occurred.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                color: AppTheme.textSecondary(context),
              ),
            ),
            const SizedBox(height: 16),
          ],
        );
    }
  }

  Widget _buildActions() {
    switch (_state) {
      case _UpdateState.checking:
        return const SizedBox.shrink();

      case _UpdateState.installing:
        return Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: BorderSide(color: AppTheme.border(context)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  'Close',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: () => UpdateService.retryDownloadedInstaller(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text(
                  'Retry Install',
                  style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        );

      case _UpdateState.upToDate:
        return Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _runCheck(forceRefresh: true),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: BorderSide(color: AppTheme.border(context)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  'Check Again',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary(context),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        );

      case _UpdateState.available:
        final hasInstaller = _checkResult?.latestRelease?.platformDownloadUrl != null;
        return Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: BorderSide(color: AppTheme.border(context)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  hasInstaller ? 'Later' : 'Close',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary(context),
                  ),
                ),
              ),
            ),
            if (hasInstaller) ...[
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: _startDownload,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    foregroundColor: Colors.white,
                    elevation: 2,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 20),
                  label: const Text(
                    'Download & Install',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ],
        );

      case _UpdateState.downloading:
        return OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
            side: BorderSide(color: AppTheme.border(context)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text(
            'Cancel',
            style: TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary(context),
            ),
          ),
        );

      case _UpdateState.error:
        if (_wasDownloadError && _checkResult?.latestRelease?.platformDownloadUrl != null) {
          return Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: BorderSide(color: AppTheme.border(context)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    'Later',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary(context),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: _startDownload,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text(
                    'Resume Download',
                    style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          );
        }
        return ElevatedButton.icon(
          onPressed: () => _runCheck(forceRefresh: true),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text(
            'Retry',
            style: TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.w600,
            ),
          ),
        );
    }
  }
}
