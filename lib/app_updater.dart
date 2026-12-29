import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';

class AppUpdateRelease {
  final String versionName;
  final int versionCode;
  final String arm64Url;
  final String armv7Url;
  final String notes;
  final String sha256;
  final String arm64Sha256;
  final String armv7Sha256;

  const AppUpdateRelease({
    required this.versionName,
    required this.versionCode,
    required this.arm64Url,
    required this.armv7Url,
    this.notes = '',
    this.sha256 = '',
    this.arm64Sha256 = '',
    this.armv7Sha256 = '',
  });

  factory AppUpdateRelease.fromJson(Map<String, dynamic> json) =>
      AppUpdateRelease(
        versionName: (json['versionName'] as String? ?? '').trim(),
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
        arm64Url: (json['arm64Url'] as String? ?? '').trim(),
        armv7Url: (json['armv7Url'] as String? ?? '').trim(),
        notes: (json['notes'] as String? ?? '').trim(),
        sha256: (json['sha256'] as String? ?? '').trim().toLowerCase(),
        arm64Sha256: (json['arm64Sha256'] as String? ?? '').trim().toLowerCase(),
        armv7Sha256: (json['armv7Sha256'] as String? ?? '').trim().toLowerCase(),
      );

  String urlForAbi(String abi) {
    final preferArm64 = abi.toLowerCase().contains('arm64');
    final primary = preferArm64 ? arm64Url : armv7Url;
    if (primary.isNotEmpty) return primary;
    return preferArm64 ? armv7Url : arm64Url;
  }

  String sha256ForAbi(String abi) {
    final preferArm64 = abi.toLowerCase().contains('arm64');
    final primary = preferArm64 ? arm64Sha256 : armv7Sha256;
    if (primary.isNotEmpty) return primary;
    return sha256;
  }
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

  static int? _parseBuildCode(String raw) {
    final idx = raw.indexOf('+');
    if (idx < 0 || idx + 1 >= raw.length) return null;
    return int.tryParse(raw.substring(idx + 1).trim());
  }

  static bool isNewerVersion(
    String remoteVersion,
    String currentVersion, {
    int? remoteVersionCode,
    int? currentVersionCode,
  }) {
    final r = _parseSemver(remoteVersion);
    final c = _parseSemver(currentVersion);
    for (var i = 0; i < 3; i++) {
      if (r[i] != c[i]) return r[i] > c[i];
    }
    final rCode = remoteVersionCode ?? _parseBuildCode(remoteVersion);
    final cCode = currentVersionCode ?? _parseBuildCode(currentVersion);
    if (rCode != null && cCode != null && rCode > 0 && cCode > 0) {
      return rCode > cCode;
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
      final newer = isNewerVersion(
        remote.versionName,
        local.versionName,
        remoteVersionCode: remote.versionCode,
        currentVersionCode: local.versionCode,
      );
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
    final filePath =
        '${updatesDir.path}/TLQLG-v${release.versionName}-${local.abi}.apk';
    final file = File(filePath);
    if (await updatesDir.exists()) {
      // Remove older cached APKs while retaining the exact target APK for
      // PERMISSION_REQUIRED retries so the user does not have to re-download.
      await for (final entity in updatesDir.list()) {
        if (entity is File &&
            entity.path.endsWith('.apk') &&
            entity.path != filePath) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } else {
      await updatesDir.create(recursive: true);
    }

    final expectedSha256 = release.sha256ForAbi(local.abi);
    var useCached = false;
    if (await file.exists()) {
      try {
        final len = await file.length();
        if (len >= 1024 * 1024) {
          if (expectedSha256.isEmpty) {
            useCached = true;
          } else {
            final actual = await computeFileSha256(file);
            useCached = actual == expectedSha256;
          }
        }
      } catch (_) {
        useCached = false;
      }
      if (!useCached) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }

    if (!useCached) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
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
        final hasher = expectedSha256.isNotEmpty ? _Sha256Sink() : null;
        final sink = file.openWrite();
        try {
          final timedRes = res.timeout(
            const Duration(seconds: 30),
            onTimeout: (eventSink) {
              eventSink.addError(
                TimeoutException(
                  'Quá thời gian chờ dữ liệu (30 giây không nhận thêm gói tin).',
                ),
              );
              eventSink.close();
            },
          );
          await for (final chunk in timedRes) {
            sink.add(chunk);
            hasher?.add(chunk);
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
          try {
            await file.delete();
          } catch (_) {}
          return 'File APK tải về chưa đầy đủ (${(received / 1024).round()} KB).';
        }
        if (hasher != null) {
          final actualHash = hasher.digestHex();
          if (actualHash != expectedSha256) {
            try {
              await file.delete();
            } catch (_) {}
            return 'Kiểm tra SHA-256 của file APK thất bại (file có thể bị hỏng khi tải).';
          }
        }
      } catch (e) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
        return 'Lỗi khi tải bản cập nhật: $e';
      } finally {
        client.close(force: true);
      }
    }

    try {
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
      return 'Lỗi khi mở trình cài đặt APK: $e';
    }
  }

  /// Computes lowercase hex SHA-256 digest of [file] in streaming chunks.
  static Future<String> computeFileSha256(File file) async {
    final sink = _Sha256Sink();
    await for (final chunk in file.openRead()) {
      sink.add(chunk);
    }
    return sink.digestHex();
  }

  /// Computes lowercase hex SHA-256 digest of [bytes].
  static String sha256Hex(List<int> bytes) {
    final sink = _Sha256Sink()..add(bytes);
    return sink.digestHex();
  }
}

/// Pure-Dart streaming FIPS 180-4 SHA-256 implementation (no external crypto dep).
class _Sha256Sink {
  static const _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  final Uint32List _h = Uint32List.fromList([
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);
  final Uint8List _buf = Uint8List(64);
  final Uint32List _w = Uint32List(64);
  int _bufLen = 0;
  int _totalBytes = 0;

  void add(List<int> data) {
    _totalBytes += data.length;
    var offset = 0;
    while (offset < data.length) {
      final take = (64 - _bufLen).clamp(0, data.length - offset);
      for (var i = 0; i < take; i++) {
        _buf[_bufLen + i] = data[offset + i] & 0xff;
      }
      _bufLen += take;
      offset += take;
      if (_bufLen == 64) {
        _processBlock();
        _bufLen = 0;
      }
    }
  }

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

  void _processBlock() {
    for (var i = 0; i < 16; i++) {
      final j = i * 4;
      _w[i] = ((_buf[j] << 24) |
              (_buf[j + 1] << 16) |
              (_buf[j + 2] << 8) |
              _buf[j + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(_w[i - 15], 7) ^ _rotr(_w[i - 15], 18) ^ (_w[i - 15] >>> 3);
      final s1 = _rotr(_w[i - 2], 17) ^ _rotr(_w[i - 2], 19) ^ (_w[i - 2] >>> 10);
      _w[i] = (_w[i - 16] + s0 + _w[i - 7] + s1) & 0xffffffff;
    }
    var a = _h[0], b = _h[1], c = _h[2], d = _h[3];
    var e = _h[4], f = _h[5], g = _h[6], h = _h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (h + s1 + ch + _k[i] + _w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      h = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    _h[0] = (_h[0] + a) & 0xffffffff;
    _h[1] = (_h[1] + b) & 0xffffffff;
    _h[2] = (_h[2] + c) & 0xffffffff;
    _h[3] = (_h[3] + d) & 0xffffffff;
    _h[4] = (_h[4] + e) & 0xffffffff;
    _h[5] = (_h[5] + f) & 0xffffffff;
    _h[6] = (_h[6] + g) & 0xffffffff;
    _h[7] = (_h[7] + h) & 0xffffffff;
  }

  String digestHex() {
    final bitLen = _totalBytes * 8;
    _buf[_bufLen++] = 0x80;
    if (_bufLen > 56) {
      while (_bufLen < 64) {
        _buf[_bufLen++] = 0;
      }
      _processBlock();
      _bufLen = 0;
    }
    while (_bufLen < 56) {
      _buf[_bufLen++] = 0;
    }
    for (var i = 7; i >= 0; i--) {
      _buf[56 + (7 - i)] = (bitLen >>> (i * 8)) & 0xff;
    }
    _processBlock();
    final sb = StringBuffer();
    for (var i = 0; i < 8; i++) {
      sb.write(_h[i].toRadixString(16).padLeft(8, '0'));
    }
    return sb.toString();
  }
}
