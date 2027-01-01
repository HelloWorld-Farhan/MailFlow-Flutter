import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';
import 'notification_service.dart';

enum UpdateDownloadStatus { idle, downloading, installing, error }

class UpdateDownloadSnapshot {
  final UpdateDownloadStatus status;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final double bytesPerSecond;
  final int? etaSeconds;
  final String? version;
  final String? errorMessage;
  final String? filePath;

  const UpdateDownloadSnapshot({
    required this.status,
    this.progress = 0.0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.bytesPerSecond = 0.0,
    this.etaSeconds,
    this.version,
    this.errorMessage,
    this.filePath,
  });

  const UpdateDownloadSnapshot.idle() : this(status: UpdateDownloadStatus.idle);
}

class ReleaseInfo {
  final String tagName;
  final String version;
  final String name;
  final String body;
  final String? publishedAt;
  final String? apkDownloadUrl;
  final int apkSize;
  final String? windowsDownloadUrl;
  final int windowsSize;
  final String? macosDownloadUrl;
  final int macosSize;

  ReleaseInfo({
    required this.tagName,
    required this.version,
    required this.name,
    required this.body,
    this.publishedAt,
    this.apkDownloadUrl,
    this.apkSize = 0,
    this.windowsDownloadUrl,
    this.windowsSize = 0,
    this.macosDownloadUrl,
    this.macosSize = 0,
  });

  String? get platformDownloadUrl {
    if (kIsWeb) return null;
    if (defaultTargetPlatform == TargetPlatform.windows) return windowsDownloadUrl;
    if (defaultTargetPlatform == TargetPlatform.android) return apkDownloadUrl;
    if (defaultTargetPlatform == TargetPlatform.macOS) return macosDownloadUrl;
    return null;
  }

  int get platformAssetSize {
    if (kIsWeb) return 0;
    if (defaultTargetPlatform == TargetPlatform.windows) return windowsSize;
    if (defaultTargetPlatform == TargetPlatform.android) return apkSize;
    if (defaultTargetPlatform == TargetPlatform.macOS) return macosSize;
    return 0;
  }

  factory ReleaseInfo.fromJson(Map<String, dynamic> json) {
    final tagName = (json['tag_name'] ?? '').toString();
    // Extract semver (e.g. '1.0.1') from any tag string format (v1.0.1, APK-MailFlow-V1.0.0, etc.)
    final match = RegExp(r'(\d+\.\d+\.\d+)').firstMatch(tagName);
    final version = match != null ? match.group(1)! : (tagName.startsWith('v') ? tagName.substring(1) : tagName);

    String? apkUrl;
    int apkSize = 0;
    String? windowsUrl;
    int windowsSize = 0;
    String? macosUrl;
    int macosSize = 0;
    final assets = json['assets'] as List<dynamic>?;
    if (assets != null) {
      for (final asset in assets) {
        final name = (asset['name'] ?? '').toString().toLowerCase();
        if (name.endsWith('.apk') && apkUrl == null) {
          apkUrl = asset['browser_download_url']?.toString();
          apkSize = (asset['size'] as num?)?.toInt() ?? 0;
        } else if (name.endsWith('.exe') && windowsUrl == null) {
          windowsUrl = asset['browser_download_url']?.toString();
          windowsSize = (asset['size'] as num?)?.toInt() ?? 0;
        } else if (name.endsWith('.dmg') && macosUrl == null) {
          macosUrl = asset['browser_download_url']?.toString();
          macosSize = (asset['size'] as num?)?.toInt() ?? 0;
        }
      }
    }

    final rawBody = json['body']?.toString() ?? 'No changelog provided.';
    return ReleaseInfo(
      tagName: tagName,
      version: version,
      name: json['name']?.toString() ?? tagName,
      body: _normalizeLegacyReleaseBody(version, rawBody),
      publishedAt: json['published_at']?.toString(),
      apkDownloadUrl: apkUrl,
      apkSize: apkSize,
      windowsDownloadUrl: windowsUrl,
      windowsSize: windowsSize,
      macosDownloadUrl: macosUrl,
      macosSize: macosSize,
    );
  }

  static String _normalizeLegacyReleaseBody(String version, String rawBody) {
    if (version == '4.0.14') {
      return '''### New Features
- Added full-width 30-character schedule name support with cleaner wrapping.
- Added unique template names in schedule Info and Body views.
- Added dynamic Today/Tomorrow/future day switching based on scheduled time.
- Added background update notifications even when the app is closed.

### Changes
- Moved template delete icon to appear cleanly without layout shift.

### Improvements
- Real-time delete spinner and per-user email limit updates.''';
    }
    if (version == '4.0.15') {
      return '''### New Features
- Added Multi-PDF modal viewer so all uploaded file names remain readable.
- Added visual date/day calendar picker across New, Edit, Draft, and Resend schedules.
- Added automatic pause/resume state syncing with backend termination protection.

### Changes
- Replaced raw release logs with clean user-friendly categorized update sections.

### Improvements
- Enforced strict 50/day sender quota and real-time Total Send counting.
- Improved 120Hz scroll smoothness across Saved Contacts, Templates, and Popups.''';
    }
    return rawBody;
  }
}

class UpdateCheckResult {
  final bool hasUpdate;
  final String currentVersion;
  final ReleaseInfo? latestRelease;
  final List<ReleaseInfo> allReleases;
  final String? errorMessage;

  UpdateCheckResult({
    required this.hasUpdate,
    required this.currentVersion,
    this.latestRelease,
    this.allReleases = const [],
    this.errorMessage,
  });
}

class UpdateService {
  static const String _repoOwner = 'HelloWorld-Farhan';
  static const String _repoName = 'MailFlow-Flutter';
  static const String _releasesListUrl =
      'https://api.github.com/repos/$_repoOwner/$_repoName/releases?per_page=50';
  static const String _latestReleaseUrl =
      'https://api.github.com/repos/$_repoOwner/$_repoName/releases/latest';
  static const String _webLatestReleaseUrl =
      'https://github.com/$_repoOwner/$_repoName/releases/latest';

  static UpdateCheckResult? _cachedResult;
  static DateTime? _cachedAt;

  /// Fetches current version and checks server releases, picking the highest semver release.
  static Future<UpdateCheckResult> checkForUpdates({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cachedResult != null &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < const Duration(minutes: 2)) {
      return _cachedResult!;
    }

    String currentVersion = '1.0.0';
    try {
      final info = await PackageInfo.fromPlatform();
      currentVersion = info.version;
    } catch (_) {}

    const headers = {
      'Accept': 'application/vnd.github.v3+json',
      'User-Agent': 'MailFlow-Updater',
      'Cache-Control': 'no-cache',
    };

    try {
      final (listRes, latestRes) = await (
        http.get(Uri.parse(_releasesListUrl), headers: headers).timeout(const Duration(seconds: 15)),
        http.get(Uri.parse(_latestReleaseUrl), headers: headers).timeout(const Duration(seconds: 15)),
      ).wait;

      ReleaseInfo? best;
      final releases = <ReleaseInfo>[];
      if (latestRes.statusCode == 200) {
        final latest = ReleaseInfo.fromJson(jsonDecode(latestRes.body));
        if (latest.platformDownloadUrl != null) best = latest;
      }
      if (listRes.statusCode == 200) {
        final rawList = jsonDecode(listRes.body) as List<dynamic>;
        for (final item in rawList) {
          final map = item as Map<String, dynamic>;
          if (map['draft'] == true || map['prerelease'] == true) continue;
          final candidate = ReleaseInfo.fromJson(map);
          if (candidate.platformDownloadUrl == null) continue;
          releases.add(candidate);
          if (best == null || isNewerVersion(candidate.version, best.version)) {
            best = candidate;
          }
        }
      }
      releases.sort((a, b) {
        if (a.version == b.version) return 0;
        return isNewerVersion(a.version, b.version) ? -1 : 1;
      });
      if (best != null) {
        if (releases.isEmpty) releases.add(best);
        final out = UpdateCheckResult(
          hasUpdate: isNewerVersion(best.version, currentVersion),
          currentVersion: currentVersion,
          latestRelease: best,
          allReleases: releases,
        );
        _cachedResult = out;
        _cachedAt = DateTime.now();
        return out;
      }

      final response = latestRes;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final release = ReleaseInfo.fromJson(data);

        final out = UpdateCheckResult(
          hasUpdate: isNewerVersion(release.version, currentVersion),
          currentVersion: currentVersion,
          latestRelease: release,
        );
        _cachedResult = out;
        _cachedAt = DateTime.now();
        return out;
      }

      // Fallback when GitHub REST API is rate-limited (403): resolve tag via web redirect (no API quota).
      if (response.statusCode == 403 || listRes.statusCode == 403) {
        final webFallback = await _checkViaWebRedirect(currentVersion);
        if (webFallback != null) {
          _cachedResult = webFallback;
          _cachedAt = DateTime.now();
          return webFallback;
        }
      }

      if (response.statusCode == 404) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVersion,
          errorMessage: 'No updates are available at the moment.',
        );
      } else {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVersion,
          errorMessage: 'Unable to check for updates right now. Please try again.',
        );
      }
    } catch (e) {
      return UpdateCheckResult(
        hasUpdate: false,
        currentVersion: currentVersion,
        errorMessage: _friendlyNetworkMessage(e),
      );
    }
  }

  static String _friendlyNetworkMessage(Object error, {bool isDownload = false}) {
    final raw = error.toString().toLowerCase();
    final isOffline = error is SocketException ||
        error is http.ClientException ||
        raw.contains('socketexception') ||
        raw.contains('failed host lookup') ||
        raw.contains('network is unreachable') ||
        raw.contains('connection') ||
        raw.contains('timed out') ||
        raw.contains('timeout');
    if (isOffline) {
      return 'No internet connection. Please connect to the internet and try again.';
    }
    return isDownload
        ? 'Unable to download the update right now. Please try again.'
        : 'Unable to check for updates right now. Please try again.';
  }

  static Future<UpdateCheckResult?> _checkViaWebRedirect(String currentVersion) async {
    try {
      final req = http.Request('GET', Uri.parse(_webLatestReleaseUrl))
        ..followRedirects = false
        ..headers['User-Agent'] = 'MailFlow-Updater';
      final streamed = await req.send().timeout(const Duration(seconds: 15));
      final location = streamed.headers['location'] ?? '';
      await streamed.stream.drain<void>();
      final match = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(location);
      if (match == null) return null;
      final tagName = match.group(1)!;
      final verMatch = RegExp(r'(\d+\.\d+\.\d+)').firstMatch(tagName);
      final version = verMatch != null ? verMatch.group(1)! : tagName.replaceFirst(RegExp(r'^v'), '');
      final release = ReleaseInfo(
        tagName: tagName,
        version: version,
        name: 'MailFlow $tagName',
        body: 'New release available.',
        apkDownloadUrl: 'https://github.com/$_repoOwner/$_repoName/releases/download/$tagName/app-release.apk',
      );
      return UpdateCheckResult(
        hasUpdate: isNewerVersion(release.version, currentVersion),
        currentVersion: currentVersion,
        latestRelease: release,
      );
    } catch (_) {
      return null;
    }
  }

  /// Compares semantic versions (e.g. '1.0.1' > '1.0.0').
  static bool isNewerVersion(String latest, String current) {
    try {
      final cleanLatest = latest.split('+').first.trim();
      final cleanCurrent = current.split('+').first.trim();

      final lParts = cleanLatest.split('.').map((p) => int.tryParse(p) ?? 0).toList();
      final cParts = cleanCurrent.split('.').map((p) => int.tryParse(p) ?? 0).toList();

      for (int i = 0; i < 3; i++) {
        final l = i < lParts.length ? lParts[i] : 0;
        final c = i < cParts.length ? cParts[i] : 0;
        if (l > c) return true;
        if (l < c) return false;
      }
      return false;
    } catch (_) {
      return latest != current;
    }
  }

  /// Ensures Android "Install unknown apps" permission is granted before opening APK updates.
  /// In-place APK updates keep all SharedPreferences/user data intact unless uninstalled.
  static Future<bool> ensureInstallPermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final status = await Permission.requestInstallPackages.status;
    if (status.isGranted) return true;
    final requested = await Permission.requestInstallPackages.request();
    return requested.isGranted;
  }

  /// App-wide download state so OTA downloads survive dialog dismissal & app minimization.
  static final ValueNotifier<UpdateDownloadSnapshot> downloadNotifier =
      ValueNotifier<UpdateDownloadSnapshot>(const UpdateDownloadSnapshot.idle());

  static Future<void> startUpdateDownload({
    required String downloadUrl,
    required String version,
  }) async {
    if (downloadNotifier.value.status == UpdateDownloadStatus.downloading) return;

    downloadNotifier.value = UpdateDownloadSnapshot(
      status: UpdateDownloadStatus.downloading,
      version: version,
    );
    await NotificationService.showUpdateDownloadProgress(
      version: version,
      progressPct: 0,
      subtitle: 'Starting download...',
      indeterminate: true,
    );

    final httpClient = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15);
    DateTime lastUiAt = DateTime.now();
    DateTime lastNotifAt = DateTime.fromMillisecondsSinceEpoch(0);
    int lastNotifPct = -1;
    double smoothedSpeed = 0.0;

    try {
      await ensureInstallPermission();

      final isWindows = !kIsWeb && Platform.isWindows;
      final isMacOs = !kIsWeb && Platform.isMacOS;
      final fileName = isWindows
          ? 'MailFlow-Windows-Setup.exe'
          : (isMacOs ? 'MailFlow-macOS.dmg' : 'MailFlow-update.apk');
      final tempDir = await getTemporaryDirectory();
      final saveFile = File('${tempDir.path}/$fileName');
      final partFile = File('${saveFile.path}.part');
      int existingBytes = await partFile.exists() ? await partFile.length() : 0;

      Future<HttpClientResponse> openStream(Uri uri, int rangeStart, int redirectsLeft) async {
        final req = await httpClient.getUrl(uri);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, 'MailFlow-Updater');
        req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (rangeStart > 0) {
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=$rangeStart-');
        }
        final res = await req.close();
        if (res.isRedirect && redirectsLeft > 0) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc != null && loc.isNotEmpty) {
            return openStream(uri.resolve(loc), rangeStart, redirectsLeft - 1);
          }
        }
        return res;
      }

      HttpClientResponse? response;
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          final res = await openStream(Uri.parse(downloadUrl), existingBytes, 5);
          if (res.statusCode == 416 && existingBytes > 0) {
            await res.drain<void>();
            if (await partFile.exists()) await partFile.delete();
            existingBytes = 0;
            continue;
          }
          if (res.statusCode != 200 && res.statusCode != 206) {
            await res.drain<void>();
            throw Exception('Download failed with status ${res.statusCode}');
          }
          response = res;
          break;
        } catch (e) {
          if (attempt == 2) rethrow;
          if (existingBytes > 0 && await partFile.exists()) {
            await partFile.delete();
            existingBytes = 0;
          }
          await Future<void>.delayed(const Duration(milliseconds: 600));
        }
      }
      if (response == null) {
        throw Exception('Unable to connect to download server.');
      }

      final isResumed = response.statusCode == 206 && existingBytes > 0;
      if (!isResumed) existingBytes = 0;
      final contentLen = response.contentLength > 0 ? response.contentLength : 0;
      final totalBytes = contentLen > 0 ? existingBytes + contentLen : 0;

      final sink = partFile.openWrite(mode: isResumed ? FileMode.append : FileMode.write);
      final writeBuffer = BytesBuilder(copy: false);
      const int flushThreshold = 262144; // 256 KB buffered writes for max throughput
      int receivedBytes = existingBytes;
      int windowBytes = 0;
      DateTime windowStart = DateTime.now();
      final downloadStart = DateTime.now();
      double? smoothedEta;

      await for (final chunk in response) {
        writeBuffer.add(chunk);
        if (writeBuffer.length >= flushThreshold) {
          sink.add(writeBuffer.takeBytes());
        }
        receivedBytes += chunk.length;
        windowBytes += chunk.length;
        final now = DateTime.now();
        final elapsedMs = now.difference(windowStart).inMilliseconds;
        if (elapsedMs >= 800) {
          final windowBps = windowBytes / (elapsedMs / 1000.0);
          final totalSec = now.difference(downloadStart).inMilliseconds / 1000.0;
          final avgBps = totalSec > 0.5 ? (receivedBytes - existingBytes) / totalSec : windowBps;
          final blendedBps = totalSec >= 1.5 ? (avgBps * 0.60 + windowBps * 0.40) : windowBps;
          smoothedSpeed = smoothedSpeed == 0.0 ? blendedBps : (smoothedSpeed * 0.80 + blendedBps * 0.20);
          windowBytes = 0;
          windowStart = now;

          if (smoothedSpeed > 1024 && totalBytes > receivedBytes) {
            final rawEta = (totalBytes - receivedBytes) / smoothedSpeed;
            smoothedEta = smoothedEta == null ? rawEta : (smoothedEta * 0.72 + rawEta * 0.28);
          } else {
            smoothedEta = null;
          }
        } else if (smoothedEta != null && smoothedSpeed > 1024 && totalBytes > receivedBytes) {
          final rawEta = (totalBytes - receivedBytes) / smoothedSpeed;
          smoothedEta = smoothedEta * 0.90 + rawEta * 0.10;
        }

        final progress = totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
        final pct = (progress * 100).round();
        final etaSec = smoothedEta != null ? smoothedEta.ceil().clamp(1, 86400) : null;

        if (now.difference(lastUiAt).inMilliseconds >= 120 || receivedBytes == totalBytes) {
          lastUiAt = now;
          downloadNotifier.value = UpdateDownloadSnapshot(
            status: UpdateDownloadStatus.downloading,
            progress: progress,
            receivedBytes: receivedBytes,
            totalBytes: totalBytes,
            bytesPerSecond: smoothedSpeed,
            etaSeconds: etaSec,
            version: version,
            filePath: saveFile.path,
          );
        }

        if (pct != lastNotifPct &&
            (pct - lastNotifPct >= 2 || now.difference(lastNotifAt).inMilliseconds >= 400)) {
          lastNotifPct = pct;
          lastNotifAt = now;
          final recMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          final totMb = totalBytes > 0 ? '${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '...';
          NotificationService.showUpdateDownloadProgress(
            version: version,
            progressPct: pct,
            subtitle: '$recMb MB / $totMb',
            indeterminate: totalBytes <= 0,
          );
        }
      }

      if (writeBuffer.isNotEmpty) {
        sink.add(writeBuffer.takeBytes());
      }
      await sink.flush();
      await sink.close();
      if (await saveFile.exists()) await saveFile.delete();
      await partFile.rename(saveFile.path);

      if (!isWindows && !isMacOs && Platform.isAndroid) {
        final size = await saveFile.length();
        final header = await saveFile.openRead(0, 2).first.catchError((_) => <int>[]);
        if (size < 100 * 1024 || header.length < 2 || header[0] != 0x50 || header[1] != 0x4B) {
          throw Exception('Downloaded file is not a valid APK package.');
        }
        final allowed = await ensureInstallPermission();
        if (!allowed) {
          throw Exception('Please allow "Install unknown apps" for MailFlow in Android Settings and tap Retry.');
        }
      }

      downloadNotifier.value = UpdateDownloadSnapshot(
        status: UpdateDownloadStatus.installing,
        progress: 1.0,
        receivedBytes: receivedBytes,
        totalBytes: totalBytes,
        version: version,
        filePath: saveFile.path,
      );
      await NotificationService.showUpdateDownloadComplete(version);

      final result = await OpenFilex.open(
        saveFile.path,
        type: (isWindows || isMacOs) ? null : 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done) {
        throw Exception(result.message);
      }
    } catch (e) {
      final msg = _friendlyNetworkMessage(e, isDownload: true);
      downloadNotifier.value = UpdateDownloadSnapshot(
        status: UpdateDownloadStatus.error,
        version: version,
        errorMessage: msg,
      );
      await NotificationService.showUpdateDownloadFailed(msg);
    } finally {
      httpClient.close();
    }
  }

  /// Re-opens the already-downloaded installer if available.
  static Future<void> retryDownloadedInstaller() async {
    final path = downloadNotifier.value.filePath;
    if (path == null || !await File(path).exists()) return;
    final isWindows = !kIsWeb && Platform.isWindows;
    final isMacOs = !kIsWeb && Platform.isMacOS;
    await OpenFilex.open(
      path,
      type: (isWindows || isMacOs) ? null : 'application/vnd.android.package-archive',
    );
  }
}

