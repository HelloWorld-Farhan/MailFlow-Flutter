import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_widgets.dart';
import '../widgets/update_dialog.dart';

class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> with WidgetsBindingObserver {
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;
  bool _alertsEnabled = true;
  String _version = '';
  int _grantedPerms = 0;
  int _totalPerms = 4;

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
    if (state == AppLifecycleState.resumed) {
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
      _version = ver;
    });
    await _refreshPermissionSummary();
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
            // ── Appearance / Theme ─────────────────────────────────────
            _sectionHeader(context, 'APPEARANCE'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 10,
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
                    ],
                  );
                },
              ),
            ).animate().fade(duration: 240.ms).slideY(begin: 0.04, end: 0),

            const SizedBox(height: 18),
            // ── Notifications & Sound ──────────────────────────────────
            _sectionHeader(context, 'NOTIFICATIONS & SOUND'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 10,
              color: AppTheme.cardBg(context),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(Icons.notifications_active_outlined, color: accent, size: 20),
                    title: Text('Campaign Alerts', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(context))),
                    subtitle: Text('Start, daily batch & completion alerts', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context))),
                    value: _alertsEnabled,
                    activeThumbColor: accent,
                    onChanged: (v) => _setPref(NotificationService.prefAlertsKey, v, () => _alertsEnabled = v),
                  ),
                  Divider(height: 1, color: AppTheme.border(context)),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(Icons.volume_up_rounded, color: accent, size: 20),
                    title: Text('Notification Sound', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(context))),
                    subtitle: Text('Play sound when mail starts or finishes', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context))),
                    value: _soundEnabled,
                    activeThumbColor: accent,
                    onChanged: (v) => _setPref(NotificationService.prefSoundKey, v, () => _soundEnabled = v),
                  ),
                  Divider(height: 1, color: AppTheme.border(context)),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(Icons.vibration_rounded, color: accent, size: 20),
                    title: Text('Vibration', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(context))),
                    subtitle: Text('Vibrate on important schedule alerts', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context))),
                    value: _vibrationEnabled,
                    activeThumbColor: accent,
                    onChanged: (v) => _setPref(NotificationService.prefVibrationKey, v, () => _vibrationEnabled = v),
                  ),
                ],
              ),
            ).animate().fade(duration: 280.ms, delay: 40.ms).slideY(begin: 0.04, end: 0),

            const SizedBox(height: 18),
            // ── Permissions ────────────────────────────────────────────
            _sectionHeader(context, 'PERMISSIONS'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 10,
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
            ).animate().fade(duration: 300.ms, delay: 80.ms).slideY(begin: 0.04, end: 0),

            const SizedBox(height: 18),
            // ── App & Updates ──────────────────────────────────────────
            _sectionHeader(context, 'APP & UPDATES'),
            GlassContainer(
              borderRadius: 18,
              blurSigma: 10,
              color: AppTheme.cardBg(context),
              padding: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.system_update_rounded, color: accent, size: 22),
                ),
                title: Text(
                  'Software Update',
                  style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 15, color: AppTheme.textPrimary(context)),
                ),
                subtitle: Text(
                  _version.isNotEmpty ? 'Current version: v$_version' : 'Check for latest release',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppTheme.textSecondary(context)),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary(context)),
                onTap: () => UpdateDialog.show(context),
              ),
            ).animate().fade(duration: 320.ms, delay: 120.ms).slideY(begin: 0.04, end: 0),
          ],
        ),
      ),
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

  Future<void> _request(Permission perm) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final status = await perm.request();
    if (status.isPermanentlyDenied) {
      await openAppSettings();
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
                  // Visual Hero Card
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
                                'Enable all permissions for reliable background scheduling & instant updates.',
                                style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: Colors.white70),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ).animate().fade(duration: 240.ms).slideY(begin: 0.04, end: 0),
                  const SizedBox(height: 16),
                  _permCard(
                    context,
                    icon: Icons.notifications_active_rounded,
                    color: AppTheme.primaryBlue,
                    title: 'Notifications',
                    subtitle: 'Alerts when campaigns start, finish a daily batch, or complete.',
                    granted: _notifGranted,
                    onEnable: () => _request(Permission.notification),
                  ),
                  _permCard(
                    context,
                    icon: Icons.alarm_on_rounded,
                    color: AppTheme.accentBlue,
                    title: 'Exact Alarms',
                    subtitle: 'Triggers scheduled mail dispatches at exact wall-clock times.',
                    granted: _alarmGranted,
                    onEnable: () => _request(Permission.scheduleExactAlarm),
                  ),
                  _permCard(
                    context,
                    icon: Icons.battery_charging_full_rounded,
                    color: AppTheme.successGreen,
                    title: 'Unrestricted Battery',
                    subtitle: 'Keeps background sync active without OS battery throttling.',
                    granted: _batteryGranted,
                    onEnable: () => _request(Permission.ignoreBatteryOptimizations),
                  ),
                  _permCard(
                    context,
                    icon: Icons.system_security_update_good_rounded,
                    color: AppTheme.warningAmber,
                    title: 'Install App Updates',
                    subtitle: 'Allows seamless one-tap installation of MailFlow APK updates.',
                    granted: _installGranted,
                    onEnable: () => _request(Permission.requestInstallPackages),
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
    required VoidCallback onEnable,
  }) {
    final badgeColor = granted ? AppTheme.successGreen : AppTheme.errorRed;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassContainer(
        borderRadius: 18,
        blurSigma: 10,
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
                        onPressed: onEnable,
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
    ).animate().fade(duration: 260.ms).slideY(begin: 0.04, end: 0);
  }
}
