import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import '../services/backend_service.dart';
import '../services/notification_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_widgets.dart';
import '../widgets/update_dialog.dart';

const MethodChannel _nativeSettingsChannel = MethodChannel('com.helloworld.mailflow/settings');

class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> with WidgetsBindingObserver {
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;
  bool _alertsEnabled = true;
  String? _soundUri;
  String _soundName = 'Default System Sound';
  String _version = '';
  int _grantedPerms = 0;
  int _totalPerms = 4;
  bool _notifPermGranted = true;
  bool _checkingUpdate = false;
  UpdateCheckResult? _updateResult;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    } else if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        FocusManager.instance.primaryFocus?.unfocus();
        SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      });
      _refreshPermissionSummary();
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    String ver = '';
    try {
      final info = await PackageInfo.fromPlatform();
      ver = info.version;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _soundEnabled = prefs.getBool(NotificationService.prefSoundKey) ?? true;
      _vibrationEnabled = prefs.getBool(NotificationService.prefVibrationKey) ?? true;
      _alertsEnabled = prefs.getBool(NotificationService.prefAlertsKey) ?? true;
      _soundUri = prefs.getString(NotificationService.prefSoundUriKey);
      _soundName = prefs.getString(NotificationService.prefSoundNameKey) ?? 'Default System Sound';
      _version = ver;
    });
    await Future.wait([
      _refreshPermissionSummary(),
      _checkUpdateInfo(forceRefresh: false),
    ]);
  }

  Future<void> _checkUpdateInfo({bool forceRefresh = true}) async {
    if (mounted) setState(() => _checkingUpdate = true);
    final res = await UpdateService.checkForUpdates(forceRefresh: forceRefresh);
    if (!mounted) return;
    setState(() {
      _updateResult = res;
      _checkingUpdate = false;
    });
  }

  Future<void> _pickNotificationSound() async {
    if (kIsWeb || !Platform.isAndroid) {
      AppTheme.showThemedSnackBar(context, 'Using Default System Sound');
      return;
    }
    try {
      final res = await _nativeSettingsChannel.invokeMapMethod<String, dynamic>(
        'pickNotificationSound',
        {'existingUri': _soundUri},
      );
      if (res == null || !mounted) return;
      final uri = res['uri']?.toString();
      final title = (res['title'] ?? 'Default System Sound').toString();
      final prefs = await SharedPreferences.getInstance();
      if (uri == null || uri.isEmpty) {
        await prefs.remove(NotificationService.prefSoundUriKey);
        await prefs.setString(NotificationService.prefSoundNameKey, 'Default System Sound');
      } else {
        await prefs.setString(NotificationService.prefSoundUriKey, uri);
        await prefs.setString(NotificationService.prefSoundNameKey, title);
      }
      if (!mounted) return;
      setState(() {
        _soundUri = uri;
        _soundName = title;
      });
      AppTheme.showThemedSnackBar(
        context,
        'Notification sound set to $title',
        icon: Icons.music_note_rounded,
      );
    } catch (_) {
      AppTheme.showThemedSnackBar(
        context,
        'Unable to open sound picker on this device',
        icon: Icons.error_outline_rounded,
        accentColor: AppTheme.errorRed,
      );
    }
  }

  Future<void> _resetDefaultSound() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(NotificationService.prefSoundUriKey);
    await prefs.setString(NotificationService.prefSoundNameKey, 'Default System Sound');
    if (!mounted) return;
    setState(() {
      _soundUri = null;
      _soundName = 'Default System Sound';
    });
    AppTheme.showThemedSnackBar(context, 'Reset to Default System Sound', icon: Icons.music_note_rounded);
  }

  Future<void> _refreshPermissionSummary() async {
    if (kIsWeb || !Platform.isAndroid) {
      if (mounted) setState(() => _grantedPerms = _totalPerms);
      return;
    }
    final results = await Future.wait([
      Permission.notification.isGranted,
      Permission.scheduleExactAlarm.isGranted,
      Permission.ignoreBatteryOptimizations.isGranted,
      Permission.requestInstallPackages.isGranted,
    ]);
    if (!mounted) return;
    setState(() {
      _notifPermGranted = results[0];
      _totalPerms = results.length;
      _grantedPerms = results.where((g) => g).length;
    });
  }

  Future<void> _setPref(String key, bool value, VoidCallback apply) async {
    setState(apply);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;
    final release = _updateResult?.latestRelease;
    final hasUpdate = _updateResult?.hasUpdate == true && release != null;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        flexibleSpace: buildGlassAppBarBackground(),
        elevation: 0,
        iconTheme: IconThemeData(color: AppTheme.textPrimary(context)),
        title: Text(
          'Settings',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: AppTheme.textPrimary(context),
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: AppTheme.border(context)),
        ),
      ),
      body: ResponsiveCenter(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          physics: const BouncingScrollPhysics(),
          children: [
            _sectionHeader(context, 'APPEARANCE'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 0,
              color: AppTheme.cardBg(context),
              padding: const EdgeInsets.all(14),
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: AppTheme.themeModeNotifier,
                builder: (context, mode, _) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.palette_outlined, size: 18, color: accent),
                          const SizedBox(width: 8),
                          Text(
                            'App Theme',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary(context),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            mode == ThemeMode.system ? 'Phone Default' : (mode == ThemeMode.dark ? 'Dark' : 'Light'),
                            style: TextStyle(fontFamily: 'Inter', fontSize: 11, fontWeight: FontWeight.w600, color: accent),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _themeOption(
                            context,
                            label: 'Light',
                            icon: Icons.light_mode_rounded,
                            selected: mode == ThemeMode.light,
                            color: AppTheme.warningAmber,
                            onTap: () => AppTheme.setThemeMode(ThemeMode.light),
                          ),
                          const SizedBox(width: 8),
                          _themeOption(
                            context,
                            label: 'Dark',
                            icon: Icons.dark_mode_rounded,
                            selected: mode == ThemeMode.dark,
                            color: AppTheme.lightBlue,
                            onTap: () => AppTheme.setThemeMode(ThemeMode.dark),
                          ),
                          const SizedBox(width: 8),
                          _themeOption(
                            context,
                            label: 'Auto',
                            icon: Icons.brightness_auto_rounded,
                            selected: mode == ThemeMode.system,
                            color: accent,
                            onTap: () => AppTheme.setThemeMode(ThemeMode.system),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Divider(height: 1, color: AppTheme.border(context)),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(Icons.speed_rounded, size: 17, color: accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Live Refresh Rate',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary(context),
                              ),
                            ),
                          ),
                          _LiveRefreshRateBadge(accent: accent),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),

            const SizedBox(height: 18),
            _sectionHeader(context, 'NOTIFICATIONS & SOUND'),
            if (!_notifPermGranted)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.errorRed.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.notifications_off_rounded, color: AppTheme.errorRed, size: 20),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Notifications permission is OFF — all alerts & sounds are blocked.',
                        style: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.errorRed),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () async {
                        try {
                          await _nativeSettingsChannel.invokeMethod('openPermissionSettings', {'type': 'notifications'});
                        } catch (_) {
                          await openAppSettings();
                        }
                      },
                      child: const Text('Enable', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    ),
                  ],
                ),
              ),
            IgnorePointer(
              ignoring: !_notifPermGranted,
              child: Opacity(
                opacity: _notifPermGranted ? 1.0 : 0.45,
                child: GlassContainer(
                  borderRadius: 18,
                  blurSigma: 0,
                  color: AppTheme.cardBg(context),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Column(
                    children: [
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(Icons.notifications_active_outlined, color: accent, size: 20),
                        title: Text('Campaign Alerts', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(context))),
                        subtitle: Text(_notifPermGranted ? 'Start, daily batch & completion alerts' : 'Blocked — enable Notifications permission', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context))),
                        value: _notifPermGranted && _alertsEnabled,
                        activeThumbColor: accent,
                        onChanged: (v) => _setPref(NotificationService.prefAlertsKey, v, () => _alertsEnabled = v),
                      ),
                      Divider(height: 1, color: AppTheme.border(context)),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(Icons.volume_up_rounded, color: accent, size: 20),
                        title: Text('Notification Sound', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(context))),
                        subtitle: Text(_notifPermGranted ? 'Play sound when mail starts or finishes' : 'Blocked — enable Notifications permission', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context))),
                        value: _notifPermGranted && _soundEnabled,
                        activeThumbColor: accent,
                        onChanged: (v) => _setPref(NotificationService.prefSoundKey, v, () => _soundEnabled = v),
                      ),
                      Divider(height: 1, color: AppTheme.border(context)),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.music_note_rounded, color: accent, size: 20),
                        title: Text('Alert Tone', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(context))),
                        subtitle: Text(_soundName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: accent, fontWeight: FontWeight.w600)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_soundUri != null && _soundUri!.isNotEmpty)
                              IconButton(
                                tooltip: 'Reset to default',
                                icon: Icon(Icons.restart_alt_rounded, size: 18, color: AppTheme.textSecondary(context)),
                                onPressed: _resetDefaultSound,
                              ),
                            Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary(context)),
                          ],
                        ),
                        onTap: _pickNotificationSound,
                      ),
                      Divider(height: 1, color: AppTheme.border(context)),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(Icons.vibration_rounded, color: accent, size: 20),
                        title: Text('Vibration', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(context))),
                        subtitle: Text('Vibrate on important schedule alerts', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context))),
                        value: _notifPermGranted && _vibrationEnabled,
                        activeThumbColor: accent,
                        onChanged: (v) => _setPref(NotificationService.prefVibrationKey, v, () => _vibrationEnabled = v),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 18),
            _sectionHeader(context, 'PERMISSIONS'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 0,
              color: AppTheme.cardBg(context),
              padding: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: (_grantedPerms == _totalPerms ? AppTheme.successGreen : AppTheme.warningAmber).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.verified_user_rounded,
                    color: _grantedPerms == _totalPerms ? AppTheme.successGreen : AppTheme.warningAmber,
                    size: 22,
                  ),
                ),
                title: Text(
                  'App Permissions',
                  style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 15, color: AppTheme.textPrimary(context)),
                ),
                subtitle: Text(
                  '$_grantedPerms of $_totalPerms permissions enabled',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _grantedPerms == _totalPerms ? AppTheme.successGreen : AppTheme.warningAmber,
                  ),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary(context)),
                onTap: () async {
                  await Navigator.push(context, BlurredPageRoute(builder: (_) => const PermissionsScreen()));
                  _refreshPermissionSummary();
                },
              ),
            ),

            const SizedBox(height: 18),
            _sectionHeader(context, 'SOFTWARE UPDATE & FEATURES'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 0,
              color: AppTheme.cardBg(context),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: (hasUpdate ? AppTheme.primaryBlue : AppTheme.successGreen).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          hasUpdate ? Icons.rocket_launch_rounded : Icons.verified_rounded,
                          color: hasUpdate ? accent : AppTheme.successGreen,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              hasUpdate
                                  ? 'Update Available: v${release.version}'
                                  : 'MailFlow ${_version.isNotEmpty ? 'v$_version' : ''}',
                              style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 15, color: AppTheme.textPrimary(context)),
                            ),
                            Text(
                              _checkingUpdate
                                  ? 'Checking latest release...'
                                  : (_updateResult?.errorMessage ?? (hasUpdate ? 'Current: v${_updateResult!.currentVersion}' : 'You are on the latest version')),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                color: hasUpdate ? accent : AppTheme.textSecondary(context),
                                fontWeight: hasUpdate ? FontWeight.w600 : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_checkingUpdate)
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    ],
                  ),
                  if (_updateResult != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _showAllUpdatesDialog(context, accent),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                            label: const Text('All Updates & Features', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          ),
                        ),
                        if (hasUpdate) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () => UpdateDialog.show(context, initialResult: _updateResult),
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.download_rounded, size: 17),
                              label: const Text('Update Now', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 18),
            _sectionHeader(context, 'FEEDBACK & SUPPORT'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 0,
              color: AppTheme.cardBg(context),
              padding: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.rate_review_rounded, color: accent, size: 22),
                ),
                title: Text(
                  'Send Feedback',
                  style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 15, color: AppTheme.textPrimary(context)),
                ),
                subtitle: Text(
                  'Share what you want updated or improved',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context)),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary(context)),
                onTap: _showFeedbackDialog,
              ),
            ),

            const SizedBox(height: 26),
            Center(
              child: Text(
                '© ${DateTime.now().year} MailFlow. All rights reserved.',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary(context).withValues(alpha: 0.8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAllUpdatesDialog(BuildContext context, Color accent) {
    final release = _updateResult?.latestRelease;
    final releases = _updateResult?.allReleases.isNotEmpty == true
        ? _updateResult!.allReleases
        : (release != null ? [release] : const <ReleaseInfo>[]);
    final expanded = <String>{};

    showBlurredDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final maxH = MediaQuery.of(ctx).size.height * 0.82;
          return Dialog(
            backgroundColor: AppTheme.cardBg(ctx),
            insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: AppTheme.border(ctx)),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(Icons.auto_awesome_rounded, color: accent, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Updates & Features',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary(ctx),
                                ),
                              ),
                              Text(
                                '${releases.length} version${releases.length == 1 ? '' : 's'} available',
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
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const BouncingScrollPhysics(),
                        itemCount: releases.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final r = releases[idx];
                          final isLatest = idx == 0;
                          final isOpen = expanded.contains(r.version);
                          return Container(
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceBg(ctx),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isOpen ? accent.withValues(alpha: 0.45) : AppTheme.border(ctx),
                              ),
                            ),
                            child: Column(
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    setDialogState(() {
                                      if (isOpen) {
                                        expanded.remove(r.version);
                                      } else {
                                        expanded.add(r.version);
                                      }
                                    });
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                    child: Row(
                                      children: [
                                        Icon(
                                          isLatest ? Icons.new_releases_rounded : Icons.history_rounded,
                                          size: 17,
                                          color: isLatest ? accent : AppTheme.textSecondary(ctx),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'v${r.version}',
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.textPrimary(ctx),
                                          ),
                                        ),
                                        if (isLatest) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: accent.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              'LATEST',
                                              style: TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w800,
                                                color: accent,
                                              ),
                                            ),
                                          ),
                                        ],
                                        const Spacer(),
                                        AnimatedRotation(
                                          turns: isOpen ? 0.5 : 0.0,
                                          duration: const Duration(milliseconds: 200),
                                          child: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: AppTheme.textSecondary(ctx)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                ClipRect(
                                  child: AnimatedSize(
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 220),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, anim) => AnimatedBuilder(
                                        animation: anim,
                                        child: child,
                                        builder: (context, child) {
                                          final sigma = (1.0 - anim.value) * 5.0;
                                          return ImageFiltered(
                                            imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                                            child: FadeTransition(opacity: anim, child: child),
                                          );
                                        },
                                      ),
                                      child: isOpen
                                          ? Padding(
                                              key: ValueKey('open_${r.version}'),
                                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Divider(height: 1, color: AppTheme.border(ctx)),
                                                  const SizedBox(height: 8),
                                                  _buildCategorizedReleaseBody(ctx, r, accent),
                                                ],
                                              ),
                                            )
                                          : SizedBox.shrink(key: ValueKey('closed_${r.version}')),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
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
  }

  Future<void> _showFeedbackDialog() async {
    if (!mounted) return;
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final customTopicCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    final categories = ['New Feature', 'UI / Design', 'Bug Fix', 'Performance', 'Templates', 'Custom'];
    String selectedCategory = categories.first;
    int rating = 0;
    bool sending = false;
    String? errorText;

    // Pre-warm the feedback video controller while the user types so submit plays in real time.
    VideoPlayerController? feedbackVideoCtrl;
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
      feedbackVideoCtrl = VideoPlayerController.asset(
        'assets/feedback_loader.mp4',
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      feedbackVideoCtrl.initialize().then((_) {
        feedbackVideoCtrl?.setLooping(true);
        feedbackVideoCtrl?.setVolume(0.0);
      }).catchError((_) {});
    }

    try {
      await showBlurredDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final accent = AppTheme.isDark(ctx) ? AppTheme.lightBlue : AppTheme.primaryBlue;
            return Dialog(
            backgroundColor: AppTheme.cardBg(ctx),
            insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: AppTheme.border(ctx)),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 520, maxHeight: MediaQuery.of(ctx).size.height * 0.86),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(Icons.rate_review_rounded, color: accent, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Send Feedback',
                                  style: TextStyle(fontFamily: 'Outfit', fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textPrimary(ctx)),
                                ),
                                Text(
                                  'Tell us what you want updated in MailFlow',
                                  style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(ctx)),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: sending ? null : () => Navigator.pop(ctx),
                            icon: Icon(Icons.close_rounded, color: AppTheme.textSecondary(ctx)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: nameCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Your Name',
                          hintText: 'e.g. Farhan Khalid',
                          filled: true,
                          fillColor: AppTheme.inputBg(ctx),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: 'Your Email ID',
                          hintText: 'you@example.com',
                          filled: true,
                          fillColor: AppTheme.inputBg(ctx),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'What would you like to update?',
                        style: TextStyle(fontFamily: 'Inter', fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textSecondary(ctx)),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final c in categories)
                            ChoiceChip(
                              label: Text(
                                c,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: selectedCategory == c ? accent : AppTheme.textPrimary(ctx),
                                ),
                              ),
                              selected: selectedCategory == c,
                              selectedColor: accent.withValues(alpha: 0.16),
                              checkmarkColor: accent,
                              side: BorderSide(
                                color: selectedCategory == c ? accent : AppTheme.border(ctx),
                              ),
                              onSelected: (_) => setDialogState(() => selectedCategory = c),
                            ),
                        ],
                      ),
                      if (selectedCategory == 'Custom') ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: customTopicCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: 'Custom Update Name',
                            hintText: 'e.g. Dark Mode Charts, Resume Link...',
                            filled: true,
                            fillColor: AppTheme.inputBg(ctx),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            'Rating:',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textSecondary(ctx)),
                          ),
                          const SizedBox(width: 8),
                          for (int i = 1; i <= 5; i++)
                            GestureDetector(
                              onTap: () => setDialogState(() => rating = i),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                child: Icon(
                                  i <= rating ? Icons.star_rounded : Icons.star_border_rounded,
                                  color: AppTheme.warningAmber,
                                  size: 24,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: msgCtrl,
                        minLines: 4,
                        maxLines: 7,
                        decoration: InputDecoration(
                          labelText: 'Feedback Details',
                          hintText: 'Describe the feature, update, or issue...',
                          alignLabelWithHint: true,
                          filled: true,
                          fillColor: AppTheme.inputBg(ctx),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      if (errorText != null) ...[
                        const SizedBox(height: 10),
                        Text(errorText!, style: const TextStyle(color: AppTheme.errorRed, fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: sending
                              ? null
                              : () async {
                                  final name = nameCtrl.text.trim();
                                  final email = emailCtrl.text.trim();
                                  final msg = msgCtrl.text.trim();
                                  final topic = selectedCategory == 'Custom'
                                      ? customTopicCtrl.text.trim()
                                      : selectedCategory;
                                  if (name.isEmpty) {
                                    setDialogState(() => errorText = 'Please enter your name.');
                                    return;
                                  }
                                  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                                    setDialogState(() => errorText = 'Please enter a valid email address.');
                                    return;
                                  }
                                  if (selectedCategory == 'Custom' && topic.isEmpty) {
                                    setDialogState(() => errorText = 'Please enter a custom update topic.');
                                    return;
                                  }
                                  if (rating < 1) {
                                    setDialogState(() => errorText = 'Please select a star rating before submitting.');
                                    return;
                                  }
                                  if (msg.isEmpty) {
                                    setDialogState(() => errorText = 'Please enter your feedback details.');
                                    return;
                                  }
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  setDialogState(() {
                                    sending = true;
                                    errorText = null;
                                  });
                                  String? submitError;
                                  final ok = await VideoProgressDialog.show(
                                    context: ctx,
                                    assetPath: 'assets/feedback_loader.mp4',
                                    preloadedController: feedbackVideoCtrl,
                                    title: 'Sending Feedback...',
                                    subtitle: 'Delivering your feedback and preparing your confirmation.',
                                    task: () => BackendService.submitFeedback(
                                      userName: name,
                                      userEmail: email,
                                      category: topic,
                                      message: msg,
                                      rating: rating,
                                      appVersion: _version.isNotEmpty ? _version : '4.0.4',
                                      deviceInfo: Platform.operatingSystem,
                                    ),
                                    onError: (e) => submitError = e.toString().replaceFirst('Exception: ', ''),
                                  );
                                  if (!ctx.mounted) return;
                                  if (ok == true) {
                                    Navigator.pop(ctx);
                                    if (mounted) {
                                      AppTheme.showThemedSnackBar(
                                        context,
                                        'Thank you! Feedback sent — check your email for confirmation.',
                                        icon: Icons.check_circle_rounded,
                                        accentColor: AppTheme.successGreen,
                                      );
                                    }
                                  } else {
                                    setDialogState(() {
                                      sending = false;
                                      errorText = submitError ?? 'Could not send feedback right now. Please try again.';
                                    });
                                  }
                                },
                          icon: sending
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.send_rounded, size: 17),
                          label: Text(sending ? 'Sending...' : 'Submit Feedback', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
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
    );
    } finally {
      await feedbackVideoCtrl?.dispose();
    }
  }

  Widget _buildCategorizedReleaseBody(BuildContext context, ReleaseInfo r, Color accent) {
    final lines = r.body
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList();
    final features = <String>[];
    final improvements = <String>[];
    for (final raw in lines) {
      var clean = raw
          .replaceFirst(RegExp(r'^[-*•]\s*'), '')
          .replaceFirst(RegExp(r'^(feat|fix|perf|chore|refactor|ci|build|docs|style|test)(\([^)]*\))?:\s*', caseSensitive: false), '')
          .trim();
      if (clean.isEmpty || RegExp(r'^release\s+v?\d+\.\d+', caseSensitive: false).hasMatch(clean)) continue;
      clean = clean[0].toUpperCase() + clean.substring(1);
      final low = raw.toLowerCase();
      if (low.startsWith('fix') ||
          low.contains('fix') ||
          low.contains('improv') ||
          low.contains('optim') ||
          low.contains('smooth') ||
          low.contains('polish') ||
          low.contains('clean') ||
          low.contains('ci:') ||
          low.contains('stabil')) {
        improvements.add(clean);
      } else {
        features.add(clean);
      }
    }
    if (features.isEmpty && improvements.isEmpty) {
      return RepaintBoundary(
        child: HtmlWidget(
          UpdateDialog.formatReleaseNotesHtml(r.body),
          textStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12.5,
            color: AppTheme.textPrimary(context),
            height: 1.4,
          ),
        ),
      );
    }

    Widget group(String title, IconData icon, Color color, List<String> items) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        height: 1.35,
                        color: AppTheme.textPrimary(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (features.isNotEmpty) group('New Features', Icons.auto_awesome_rounded, accent, features),
        if (features.isNotEmpty && improvements.isNotEmpty) const SizedBox(height: 8),
        if (improvements.isNotEmpty) group('Improvements', Icons.build_circle_outlined, AppTheme.successGreen, improvements),
      ],
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: AppTheme.textSecondary(context),
        ),
      ),
    );
  }

  Widget _themeOption(
    BuildContext context, {
    required String label,
    required IconData icon,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.14) : AppTheme.surfaceBg(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? color : AppTheme.border(context),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 20, color: selected ? color : AppTheme.textSecondary(context)),
              const SizedBox(height: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? color : AppTheme.textPrimary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> with WidgetsBindingObserver {
  bool _notifGranted = true;
  bool _alarmGranted = true;
  bool _batteryGranted = true;
  bool _installGranted = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAll();
    }
  }

  Future<void> _checkAll() async {
    if (kIsWeb || !Platform.isAndroid) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final res = await Future.wait([
      Permission.notification.isGranted,
      Permission.scheduleExactAlarm.isGranted,
      Permission.ignoreBatteryOptimizations.isGranted,
      Permission.requestInstallPackages.isGranted,
    ]);
    if (!mounted) return;
    setState(() {
      _notifGranted = res[0];
      _alarmGranted = res[1];
      _batteryGranted = res[2];
      _installGranted = res[3];
      _loading = false;
    });
  }

  Future<void> _requestOrRedirect(Permission perm, String nativeType) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final alreadyGranted = await perm.isGranted;
      if (alreadyGranted) {
        await _nativeSettingsChannel.invokeMethod('openPermissionSettings', {'type': nativeType});
      } else {
        final status = await perm.request();
        if (!status.isGranted) {
          await _nativeSettingsChannel.invokeMethod('openPermissionSettings', {'type': nativeType});
        }
      }
    } catch (_) {
      try {
        await openAppSettings();
      } catch (_) {}
    }
    await _checkAll();
  }

  @override
  Widget build(BuildContext context) {
    final grantedCount = [_notifGranted, _alarmGranted, _batteryGranted, _installGranted].where((e) => e).length;
    final accent = AppTheme.isDark(context) ? AppTheme.lightBlue : AppTheme.primaryBlue;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        flexibleSpace: buildGlassAppBarBackground(),
        elevation: 0,
        iconTheme: IconThemeData(color: AppTheme.textPrimary(context)),
        title: Text(
          'Permissions',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: AppTheme.textPrimary(context),
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: AppTheme.border(context)),
        ),
      ),
      body: ResponsiveCenter(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                physics: const BouncingScrollPhysics(),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1D4ED8), Color(0xFF2563EB), Color(0xFF0EA5E9)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.admin_panel_settings_rounded, color: Colors.white, size: 30),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$grantedCount of 4 Active',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'Tap any permission card below to enable or manage it in phone settings.',
                                style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _permCard(
                    context,
                    icon: Icons.notifications_active_rounded,
                    color: AppTheme.primaryBlue,
                    title: 'Notifications',
                    subtitle: 'Alerts when campaigns start, finish a daily batch, or complete.',
                    granted: _notifGranted,
                    onTap: () => _requestOrRedirect(Permission.notification, 'notifications'),
                  ),
                  _permCard(
                    context,
                    icon: Icons.alarm_on_rounded,
                    color: AppTheme.accentBlue,
                    title: 'Exact Alarms',
                    subtitle: 'Triggers scheduled mail dispatches at exact wall-clock times.',
                    granted: _alarmGranted,
                    onTap: () => _requestOrRedirect(Permission.scheduleExactAlarm, 'alarms'),
                  ),
                  _permCard(
                    context,
                    icon: Icons.battery_charging_full_rounded,
                    color: AppTheme.successGreen,
                    title: 'Unrestricted Battery',
                    subtitle: 'Keeps background sync active without OS battery throttling.',
                    granted: _batteryGranted,
                    onTap: () => _requestOrRedirect(Permission.ignoreBatteryOptimizations, 'battery'),
                  ),
                  _permCard(
                    context,
                    icon: Icons.system_security_update_good_rounded,
                    color: AppTheme.warningAmber,
                    title: 'Install App Updates',
                    subtitle: 'Allows seamless one-tap installation of MailFlow APK updates.',
                    granted: _installGranted,
                    onTap: () => _requestOrRedirect(Permission.requestInstallPackages, 'install'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: openAppSettings,
                    icon: Icon(Icons.settings_applications_rounded, size: 18, color: accent),
                    label: const Text('Open Android App Settings'),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _permCard(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required bool granted,
    required VoidCallback onTap,
  }) {
    final badgeColor = granted ? AppTheme.successGreen : AppTheme.errorRed;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: GlassContainer(
          borderRadius: 18,
          blurSigma: 0,
          color: AppTheme.cardBg(context),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [color, color.withValues(alpha: 0.7)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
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
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary(context),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            granted ? 'ON' : 'OFF',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: badgeColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: AppTheme.textSecondary(context),
                      ),
                    ),
                    if (!granted) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 32,
                        child: ElevatedButton(
                          onPressed: onTap,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('Enable Permission', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ],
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

class _LiveRefreshRateBadge extends StatefulWidget {
  final Color accent;
  const _LiveRefreshRateBadge({required this.accent});

  @override
  State<_LiveRefreshRateBadge> createState() => _LiveRefreshRateBadgeState();
}

class _LiveRefreshRateBadgeState extends State<_LiveRefreshRateBadge> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _hz = ValueNotifier<int>(60);
  Duration _windowStart = Duration.zero;
  int _frameCount = 0;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      if (_windowStart == Duration.zero) {
        _windowStart = elapsed;
        _frameCount = 0;
        return;
      }
      _frameCount++;
      final dtMs = (elapsed - _windowStart).inMilliseconds;
      if (dtMs >= 500 && _frameCount > 0) {
        final measured = (_frameCount * 1000 / dtMs).round().clamp(1, 240);
        if (_hz.value != measured) _hz.value = measured;
        _windowStart = elapsed;
        _frameCount = 0;
      }
    });
    _ticker.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seeded) {
      _seeded = true;
      final displayHz = View.of(context).display.refreshRate.round();
      if (displayHz > 0) _hz.value = displayHz;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _hz.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _hz,
      builder: (context, hz, _) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: widget.accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: widget.accent.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(color: AppTheme.successGreen, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              '$hz Hz',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: widget.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
