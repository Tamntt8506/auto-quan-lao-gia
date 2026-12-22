import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

class AppUpdateRelease {
  final String versionName;
  final int versionCode;
  final String arm64Url;
  final String armv7Url;
  final String notes;

  const AppUpdateRelease({
    required this.versionName,
    required this.versionCode,
    required this.arm64Url,
    required this.armv7Url,
    this.notes = '',
  });

  factory AppUpdateRelease.fromJson(Map<String, dynamic> json) =>
      AppUpdateRelease(
        versionName: (json['versionName'] as String? ?? '').trim(),
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
        arm64Url: (json['arm64Url'] as String? ?? '').trim(),
        armv7Url: (json['armv7Url'] as String? ?? '').trim(),
        notes: (json['notes'] as String? ?? '').trim(),
      );

  String urlForAbi(String abi) =>
      abi.toLowerCase().contains('arm64') ? arm64Url : armv7Url;
}

class LocalAppInfo {
  final String versionName;
  final int versionCode;
  final String abi;
  final String cacheDir;

  const LocalAppInfo({
    required this.versionName,
    required this.versionCode,
    required this.abi,
    required this.cacheDir,
  });
}

class AppUpdater {
  static const MethodChannel _channel =
      MethodChannel('auto_quan/accessibility');

  static const String manifestUrl =
      'https://raw.githubusercontent.com/Tamntt8506/auto-quan-lao-gia/codex-apk/latest.json';

  static List<int> _parseSemver(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    final parts = cleaned.split('.');
    return [
      for (var i = 0; i < 3; i++)
        i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    ];
  }

  static bool isNewerVersion(String remoteVersion, String currentVersion) {
    final r = _parseSemver(remoteVersion);
    final c = _parseSemver(currentVersion);
    for (var i = 0; i < 3; i++) {
      if (r[i] != c[i]) return r[i] > c[i];
    }
    return false;
  }

  static Future<LocalAppInfo?> getLocalAppInfo() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getAppUpdateInfo');
      if (raw == null) return null;
      return LocalAppInfo(
        versionName: (raw['versionName'] as String? ?? '').trim(),
        versionCode: (raw['versionCode'] as num?)?.toInt() ?? 0,
        abi: (raw['abi'] as String? ?? 'arm64').trim(),
        cacheDir: (raw['cacheDir'] as String? ?? '').trim(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<({LocalAppInfo local, AppUpdateRelease remote, bool hasUpdate})?>
      checkForUpdate({String url = manifestUrl}) async {
    final local = await getLocalAppInfo();
    if (local == null || local.versionName.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final remote = AppUpdateRelease.fromJson(decoded);
      if (remote.versionName.isEmpty) return null;
      final newer = isNewerVersion(remote.versionName, local.versionName);
      return (local: local, remote: remote, hasUpdate: newer);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> downloadAndInstall(
    AppUpdateRelease release,
    LocalAppInfo local, {
    void Function(double progress)? onProgress,
  }) async {
    final downloadUrl = release.urlForAbi(local.abi);
    if (downloadUrl.isEmpty || local.cacheDir.isEmpty) {
      return 'Không tìm thấy link tải phù hợp cho kiến trúc ${local.abi}.';
    }
    final updatesDir = Directory('${local.cacheDir}/updates');
    if (await updatesDir.exists()) {
      // Remove older cached APKs so phone storage stays clean.
      await for (final entity in updatesDir.list()) {
        if (entity is File && entity.path.endsWith('.apk')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } else {
      await updatesDir.create(recursive: true);
    }

    final filePath =
        '${updatesDir.path}/TLQLG-v${release.versionName}-${local.abi}.apk';
    final file = File(filePath);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(downloadUrl));
      req.followRedirects = true;
      req.maxRedirects = 6;
      final res = await req.close().timeout(const Duration(seconds: 45));
      if (res.statusCode != 200) {
        return 'Tải bản cập nhật thất bại (HTTP ${res.statusCode}).';
      }
      final total = res.contentLength;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received < 1024 * 1024) {
        return 'File APK tải về chưa đầy đủ (${(received / 1024).round()} KB).';
      }
      onProgress?.call(1.0);
      final status = await _channel.invokeMethod<String>(
        'installApk',
        {'path': filePath},
      );
      if (status == 'PERMISSION_REQUIRED') {
        return 'Vui lòng bật "Cho phép cài đặt ứng dụng không xác định" cho TLQLG rồi bấm "Tải & Cài đặt ngay" lại 1 lần nữa.';
      }
      if (status != 'LAUNCHED') {
        return 'Không mở được trình cài đặt APK của Android ($status).';
      }
      return null;
    } catch (e) {
      return 'Lỗi khi tải bản cập nhật: $e';
    } finally {
      client.close(force: true);
    }
  }
}
