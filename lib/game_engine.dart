import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'account_profile.dart';
import 'auto_scheduler.dart';

class GameText {
  final String text;
  final double x;
  final double y;
  final double height;
  final double right;

  double get left => 2 * x - right;
  double get width => (right - left) < 0 ? 0.0 : (right - left);

  GameText.fromMap(Map<dynamic, dynamic> m)
      : text = m['text'] as String,
        x = ((m['left'] as num) + (m['right'] as num)) / 2,
        y = ((m['top'] as num) + (m['bottom'] as num)) / 2,
        right = (m['right'] as num).toDouble(),
        height = ((m['bottom'] as num) - (m['top'] as num)).toDouble();
}

class GameEngine {
  static const channel = MethodChannel('auto_quan/accessibility');
  static const _estateAvatarIssue =
      'Đã nhận diện Phủ trạch nhưng chưa mở được avatar nhân vật.';

  bool cancelled = false;
  bool stayInCity = false;
  String? loginIssue;
  int avatarTapAttempt = 0;
  DateTime? _lastNetworkRetryAt;
  DateTime? _lastTouchUnlockAt;

  void stop() {
    cancelled = true;
  }

  void reset() {
    cancelled = false;
    stayInCity = false;
    loginIssue = null;
    avatarTapAttempt = 0;
    _lastNetworkRetryAt = null;
    _lastTouchUnlockAt = null;
  }

  Future<bool> systemBack() async {
    if (cancelled) return false;
    try {
      return await channel.invokeMethod<bool>('systemBack') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> openGame() async {
    if (cancelled) return false;
    return await channel.invokeMethod<bool>('openGame') ?? false;
  }

  Future<List<GameText>> scan() async {
    if (cancelled) return [];

    try {
      final data = await channel
          .invokeListMethod<dynamic>('scanGame')
          .timeout(const Duration(seconds: 15));

      return (data ?? [])
          .map((m) => GameText.fromMap(m as Map))
          .toList();
    } on TimeoutException {
      throw PlatformException(
        code: 'SCAN_FAILED',
        message: 'Scan timed out',
        details: 'SCAN_TIMEOUT',
      );
    }
  }

  static const Map<int, String> _vietnameseFold = {
    0x00e0: 'a', 0x00e1: 'a', 0x1ea3: 'a', 0x00e3: 'a', 0x1ea1: 'a',
    0x0103: 'a', 0x1eb1: 'a', 0x1eaf: 'a', 0x1eb3: 'a', 0x1eb5: 'a', 0x1eb7: 'a',
    0x00e2: 'a', 0x1ea7: 'a', 0x1ea5: 'a', 0x1ea9: 'a', 0x1eab: 'a', 0x1ead: 'a',
    0x00e8: 'e', 0x00e9: 'e', 0x1ebb: 'e', 0x1ebd: 'e', 0x1eb9: 'e',
    0x00ea: 'e', 0x1ec1: 'e', 0x1ebf: 'e', 0x1ec3: 'e', 0x1ec5: 'e', 0x1ec7: 'e',
    0x00ec: 'i', 0x00ed: 'i', 0x1ec9: 'i', 0x0129: 'i', 0x1ecb: 'i',
    0x00f2: 'o', 0x00f3: 'o', 0x1ecf: 'o', 0x00f5: 'o', 0x1ecd: 'o',
    0x00f4: 'o', 0x1ed3: 'o', 0x1ed1: 'o', 0x1ed5: 'o', 0x1ed7: 'o', 0x1ed9: 'o',
    0x01a1: 'o', 0x1edd: 'o', 0x1edb: 'o', 0x1edf: 'o', 0x1ee1: 'o', 0x1ee3: 'o',
    0x00f9: 'u', 0x00fa: 'u', 0x1ee7: 'u', 0x0169: 'u', 0x1ee5: 'u',
    0x01b0: 'u', 0x1eeb: 'u', 0x1ee9: 'u', 0x1eed: 'u', 0x1eef: 'u', 0x1ef1: 'u',
    0x1ef3: 'y', 0x00fd: 'y', 0x1ef7: 'y', 0x1ef9: 'y', 0x1ef5: 'y',
    0x0111: 'd',
    0x0101: 'a', 0x00e4: 'a', 0x00e5: 'a', 0x0105: 'a',
    0x0113: 'e', 0x0115: 'e', 0x0117: 'e', 0x0119: 'e', 0x011b: 'e', 0x00eb: 'e',
    0x012b: 'i', 0x012d: 'i', 0x012f: 'i', 0x00ef: 'i', 0x00ee: 'i', 0x0131: 'i',
    0x014d: 'o', 0x014f: 'o', 0x0151: 'o', 0x00f6: 'o', 0x00f8: 'o',
    0x016b: 'u', 0x016d: 'u', 0x016f: 'u', 0x0171: 'u', 0x0173: 'u', 0x00fc: 'u', 0x00fb: 'u',
    0x0107: 'c', 0x0109: 'c', 0x010b: 'c', 0x010d: 'c', 0x00e7: 'c',
    0x0144: 'n', 0x0146: 'n', 0x0148: 'n', 0x00f1: 'n',
    0x015b: 's', 0x015d: 's', 0x015f: 's', 0x0161: 's',
    0x017a: 'z', 0x017c: 'z', 0x017e: 'z', 0x00ff: 'y', 0x0177: 'y',
  };

  String normalize(String text) {
    return text.trim().toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  String foldVietnamese(String text) {
    final lower = normalize(text);
    final out = StringBuffer();
    for (final rune in lower.runes) {
      if (rune >= 0x0300 && rune <= 0x036f) continue;
      out.write(_vietnameseFold[rune] ?? String.fromCharCode(rune));
    }
    return out.toString();
  }

  static final Map<String, List<RegExp>> _stylizedAliases = {
    'hoang cung': [RegExp(r'^hoang\s*[co0e]?c*un[gq]?$')],
    'thu vien': [RegExp(r'^t[hau][euview]?\s*v[il]?[eê]n$')],
    'binh kho': [RegExp(r'^k?(?:binh|biuk|bick|bik|buk+h?|buwk)\s*k[hkliu]?[o0aiue]+$')],
    'luu day': [RegExp(r'^[0-9]?(?:luu|peu|leu|pau|puu|pu)\s*t?d[aoe]?[yg]$')],
    'nha lao': [RegExp(r'^n[hl]k?[ao]\s*[lp]?[ao]{1,2}$')],
    'nha mon': [RegExp(r'^s?n[hlk]{0,2}[aol]\s*[mn][o0u][nwm]?$')],
    'ngan hieu': [RegExp(r'^[a-z]{0,2}(?:ng|mg|kg|ig|lg)[aou@]+n?\s*h[il]?[eê]?u$')],
    'lien minh': [RegExp(r'^[0-9a-z]{0,2}[lrpf][il][eê]n\s*(?:[nml]{0,2}[il]n[hlka-z]*|inli)$')],
    'dien vo': [RegExp(r'^d[ilt.,]{1,3}\s*v[ao0]?$')],
    'tang kinh cac': [RegExp(r'^tang\s*kin[hk]+\s*c(?:[ao]c|k?s)$')],
    'xep hang': [RegExp(r'^(?:dao\s*cu[,\s]*)?[a-z]{0,2}xep\s*h[ao][nuwm]?[gq]$')],
    'thao phat': [RegExp(r'^t[hr]?[aeio0]+\s*p?h?[aeio0gu]?t$')],
    'thong thuong': [RegExp(r'^[as]?t[hk][oeus](?:ns?|ng?|mg?)?\s*t[hk][euoikcl]+c?o?[mn]?g?$')],
    'tham hoi': [RegExp(r'^s?th[aouiedt]{0,2}m\s*[hf][fho06ijl1]{1,4}$')],
    'noi cac': [RegExp(r'^n[o0][ij1l]\s*c[aoe][ceg]?$')],
    'xuat phu': [RegExp(r'^xuat\s*ph[uv]$')],
    've phu': [RegExp(r'^ve\s*ph[uv]$')],
    'su tiet quan phu': [RegExp(r'^(?:su|s[uv]?)\s*tiet\s*quan\s*ph[uv]$')],
    'quan phu': [RegExp(r'^quan\s*ph[uv]$')],
    'su tiet': [RegExp(r'^su\s*tiet$')],
    'thong tin cu diem': [RegExp(r'^thong\s*tin\s*cu\s*diem$')],
    'phu ban': [RegExp(r'^ph[uv]\s*b[ao]n$')],
    'nhat ky duong thien': [RegExp(r'^nh[ao]t\s*k[yv]\s*duong\s*thien$')],
    'che tao 1 lan': [RegExp(r'^che\s*tao\s*1\s*l?[ao]?n$')],
    'che tao 10 lan': [RegExp(r'^che\s*tao\s*1[0o]\s*l?[ao]?n$')],
  };

  String _compactFold(String text) =>
      foldVietnamese(text).replaceAll(RegExp(r'[^a-z0-9]'), '');

  int _parseOcrInt(String raw) =>
      int.parse(raw.replaceAll(RegExp(r'[Oo]'), '0'));

  bool matchesText(String actual, String expected) {
    final a = normalize(actual);
    final b = normalize(expected);
    if (a == b) return true;
    final fa = foldVietnamese(a);
    final fb = foldVietnamese(b);
    if (fa == fb) return true;
    final ca = _compactFold(a);
    final cb = _compactFold(b);
    if (cb.isNotEmpty && ca == cb) return true;
    final aliases = _stylizedAliases[fb];
    return aliases != null && aliases.any((pattern) => pattern.hasMatch(fa));
  }

  bool containsText(String actual, String needle) {
    final a = normalize(actual);
    final b = normalize(needle);
    if (a.contains(b) || foldVietnamese(a).contains(foldVietnamese(b))) {
      return true;
    }
    final cb = _compactFold(b);
    return cb.length >= 4 && _compactFold(a).contains(cb);
  }

  List<({GameText item, double tapX, double tapY})> _resolveLabelMatches(
    List<GameText> items,
    String target,
  ) {
    final exact = items
        .where((item) => normalize(item.text) == normalize(target))
        .map((item) => (item: item, tapX: item.x, tapY: item.y))
        .toList();
    if (exact.isNotEmpty) return exact;

    final whole = items
        .where((item) => matchesText(item.text, target))
        .map((item) => (item: item, tapX: item.x, tapY: item.y))
        .toList();
    if (whole.isNotEmpty) return whole;

    final fb = foldVietnamese(target);
    if (fb.isEmpty) return const [];
    final phrasePattern = RegExp(
      '(^|[^a-z0-9])${RegExp.escape(fb)}(?=[^a-z0-9]|\$)',
    );
    final merged = <({GameText item, double tapX, double tapY})>[];
    for (final item in items) {
      final line = foldVietnamese(item.text);
      final match = phrasePattern.firstMatch(line);
      if (match != null && line.isNotEmpty) {
        final start = match.start + match.group(1)!.length;
        final frac = ((start + match.end) / 2) / line.length;
        final tapX = item.width > 0 ? item.left + item.width * frac : item.x;
        merged.add((item: item, tapX: tapX, tapY: item.y));
      }
    }
    return merged;
  }

  Future<bool> tapText(String target) async {
    if (cancelled || target.trim().isEmpty) return false;

    final items = await scan();

    return tapRecognizedText(items, target);
  }

  Future<bool> tapRecognizedText(List<GameText> items, String target) async {
    final matches = _resolveLabelMatches(items, target);
    if (cancelled || matches.length != 1) return false;

    final hit = matches.single;
    return gameGesture(hit.tapX, hit.tapY);
  }

  bool _isVersionSplashLogin(List<GameText> screen) =>
      !_isAccountForm(screen) &&
      !_isAccountPicker(screen) &&
      !_isSavedAccountList(screen) &&
      _accountSwitchOnEntry(screen) == null &&
      _hasLabels(screen, ['Đăng nhập']) &&
      screen.any(
        (i) => RegExp(r'\bv\d+\.\d+', caseSensitive: false).hasMatch(i.text),
      );

  bool _isLoadingScreen(List<GameText> screen) =>
      _hasLabels(screen, ['Đang tải']) ||
      screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('dang tai') ||
            f.contains('dang ket noi') ||
            f.contains('tai tai nguyen');
      });

  Future<List<GameText>> openAccountMenu({
    required Future<bool> Function() tapRecognizedAvatar,
    Future<bool> Function(GameText)? muteEstateNotice,
    Future<bool> Function()? recoverEstateVisually,
    Future<bool> Function()? tapEntryAccountSwitchVisually,
    Future<bool> Function()? recoverToEstate,
    bool preferQuickBackExit = false,
    int depth = 0,
  }) async {
    bool isLoginSurface(List<GameText> items) =>
        _isAccountPicker(items) ||
        _isAccountForm(items) ||
        _isSavedAccountList(items);

    bool isRecognizedMenuScreen(List<GameText> items) =>
        isLoginSurface(items) ||
        _isVersionSplashLogin(items) ||
        _isReturnToServerDialog(items) ||
        _isExitGameDialog(items) ||
        _isServerListDialog(items) ||
        _isVersionChangelog(items) ||
        _isEstateNotice(items) ||
        _isEstateReminder(items) ||
        _isFortunePacket(items) ||
        _isFortuneDisableConfirm(items) ||
        _isSessionReconnectDialog(items) ||
        _accountSwitchOnEntry(items) != null ||
        _hasLabels(items, ['Thông tin tài khoản', 'Đổi server']) ||
        _hasLabels(items, ['Thông tin người chơi', 'Cài đặt']) ||
        _hasLabels(items, ['Về Phủ', 'Kinh Thành']) ||
        _hasLabels(items, ['Thư tín']) ||
        _hasLabels(items, ['Nội dung thư']) ||
        _isEstateHome(items);

    var unrecognizedStreak = 0;
    var lastUnrecognized = <GameText>[];
    var screen = await _waitForScreen(
      (items) {
        if (isRecognizedMenuScreen(items)) {
          unrecognizedStreak = 0;
          return true;
        }
        if (items.isNotEmpty &&
            !_isLoadingScreen(items) &&
            !_isNetworkRetryDialog(items)) {
          unrecognizedStreak++;
          lastUnrecognized = items;
        } else {
          unrecognizedStreak = 0;
        }
        return false;
      },
      abortWait: () => unrecognizedStreak >= 3,
      timeout: const Duration(seconds: 28),
    );
    debugPrint('[TLQLG] openAccountMenu initial items=${screen.length} depth=$depth');

    if (screen.isEmpty && lastUnrecognized.isNotEmpty && !cancelled) {
      // Unrecognized in-game sub-screen (e.g. Phụ Bản, Môn Khách, Binh Khố):
      // recover early instead of stalling 28s and tapping sky.
      debugPrint('[TLQLG] openAccountMenu unrecognized sub-screen; recovering early');
      var recovered = false;
      if (recoverToEstate != null) {
        recovered = await recoverToEstate();
      } else if (preferQuickBackExit) {
        for (var back = 0; back < 2 && !cancelled; back++) {
          await systemBack();
          await Future<void>.delayed(const Duration(milliseconds: 450));
          final probed = await _waitForScreen(
            isRecognizedMenuScreen,
            timeout: const Duration(milliseconds: 1400),
          );
          if (probed.isNotEmpty) {
            screen = probed;
            recovered = true;
            break;
          }
        }
      } else if (_hasLabels(lastUnrecognized, ['Phủ Trạch'])) {
        recovered = await tapRecognizedText(lastUnrecognized, 'Phủ Trạch');
      } else if (_hasLabels(lastUnrecognized, ['Về Phủ'])) {
        recovered = await tapRecognizedText(lastUnrecognized, 'Về Phủ');
      } else if (_hasLabels(lastUnrecognized, ['Thoát'])) {
        recovered = await tapRecognizedText(lastUnrecognized, 'Thoát');
      }
      if (screen.isEmpty && !recovered && !cancelled) {
        // Fallback: try systemBack + dismiss common modals before giving up on unrecognized sub-screens.
        for (var back = 0; back < 3 && !cancelled; back++) {
          await systemBack();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          final probed = await safeScan();
          if (_isExitGameDialog(probed)) {
            await tapRecognizedText(probed, 'Hủy');
            await Future<void>.delayed(const Duration(milliseconds: 450));
            continue;
          }
          if (_hasLabels(probed, ['Thoát'])) {
            await tapRecognizedText(probed, 'Thoát');
            await Future<void>.delayed(const Duration(milliseconds: 450));
            continue;
          }
          if (_hasLabels(probed, ['Phủ Trạch']) && !_isEstateHome(probed)) {
            await tapRecognizedText(probed, 'Phủ Trạch');
            await Future<void>.delayed(const Duration(milliseconds: 550));
          }
          if (isRecognizedMenuScreen(probed)) {
            screen = probed;
            recovered = true;
            break;
          }
        }
      }
      if (screen.isEmpty && recovered && depth < 2 && !cancelled) {
        return openAccountMenu(
          tapRecognizedAvatar: tapRecognizedAvatar,
          muteEstateNotice: muteEstateNotice,
          recoverEstateVisually: recoverEstateVisually,
          tapEntryAccountSwitchVisually: tapEntryAccountSwitchVisually,
          recoverToEstate: recoverToEstate,
          preferQuickBackExit: preferQuickBackExit,
          depth: depth + 1,
        );
      }
      if (screen.isEmpty && !recovered) {
        loginIssue = 'Đang ở màn hình phụ trong game, không mở được mục Đổi tài khoản.';
        return [];
      }
    }

    var estateConfirmed = false;
    Future<List<GameText>> waitAfterSwitch() => _waitForAccountScreen(
      'Sau khi bấm Đổi tài khoản, chờ hộp chọn phương thức hoặc biểu mẫu đăng nhập',
      isLoginSurface,
    );
    if (_isVersionSplashLogin(screen)) {
      if (await tapRecognizedText(screen, 'Đăng nhập')) {
        screen = await _waitForScreen(
          (items) =>
              !_isVersionSplashLogin(items) &&
              (isLoginSurface(items) ||
                  _accountSwitchOnEntry(items) != null ||
                  _isEstateHome(items) ||
                  _isSessionReconnectDialog(items)),
          timeout: const Duration(seconds: 10),
        );
      }
    }
    if (_isExitGameDialog(screen)) {
      await tapRecognizedText(screen, 'Hủy');
      screen = await _waitForScreen(
        (items) =>
            isLoginSurface(items) ||
            _isReturnToServerDialog(items) ||
            _isServerListDialog(items) ||
            _accountSwitchOnEntry(items) != null ||
            _isEstateHome(items),
        timeout: const Duration(seconds: 6),
      );
    }
    if (_isServerListDialog(screen)) {
      await _dismissServerListDialog(screen);
      screen = await _waitForScreen(
        (items) =>
            _accountSwitchOnEntry(items) != null ||
            isLoginSurface(items),
        timeout: const Duration(seconds: 6),
      );
    }
    if (_hasLabels(screen, ['Thư tín']) || _hasLabels(screen, ['Nội dung thư'])) {
      for (var closeTry = 0; closeTry < 2 && !cancelled; closeTry++) {
        final h = screen.where((i) {
          final t = foldVietnamese(i.text);
          return t == 'thu tin' || t == 'noi dung thu';
        }).firstOrNull;
        if (h == null) break;
        final exit = _resolveLabelMatches(screen, 'Xuất Phủ').firstOrNull?.item;
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final width = exit != null && exit.right > 0
            ? exit.right * 1.02
            : (maxR > 480 ? maxR : 720.0);
        await gameGesture(width * 0.90, h.y);
        screen = await _waitForScreen(
          (items) =>
              _isEstateHome(items) ||
              _hasLabels(items, ['Thư tín']) ||
              _hasLabels(items, ['Về Phủ', 'Kinh Thành']),
          timeout: const Duration(seconds: 4),
        );
        if (_isEstateHome(screen)) break;
      }
    }
    if (_hasLabels(screen, ['Về Phủ', 'Kinh Thành']) && !_isEstateHome(screen)) {
      if (await tapRecognizedText(screen, 'Về Phủ')) {
        screen = await _waitForScreen(
          (items) =>
              _isEstateHome(items) ||
              _isVersionChangelog(items) ||
              _isEstateNotice(items) ||
              _isEstateReminder(items) ||
              _isFortunePacket(items) ||
              _isFortuneDisableConfirm(items),
        );
      }
    }
    if (_isSessionReconnectDialog(screen)) {
      if (await tapRecognizedText(screen, 'Xác nhận')) {
        final afterReconnect = await _waitForAccountScreen(
          'Sau khi bấm Xác nhận mất kết nối, chờ màn hình đăng nhập',
          (items) =>
              !_isSessionReconnectDialog(items) &&
              (_isAccountPicker(items) ||
                  _isAccountForm(items) ||
                  _isSavedAccountList(items) ||
                  _isVersionSplashLogin(items) ||
                  _accountSwitchOnEntry(items) != null ||
                  _isEstateHome(items)),
        );
        if (afterReconnect.isEmpty || depth >= 2) return [];
        return openAccountMenu(
          tapRecognizedAvatar: tapRecognizedAvatar,
          muteEstateNotice: muteEstateNotice,
          recoverEstateVisually: recoverEstateVisually,
          tapEntryAccountSwitchVisually: tapEntryAccountSwitchVisually,
          recoverToEstate: recoverToEstate,
          preferQuickBackExit: preferQuickBackExit,
          depth: depth + 1,
        );
      }
    }
    if (_isVersionChangelog(screen) ||
        _isEstateNotice(screen) ||
        _isEstateReminder(screen) ||
        _isFortunePacket(screen) ||
        _isFortuneDisableConfirm(screen)) {
      screen = await _waitForEstate(initial: screen, muteNotice: muteEstateNotice);
    }
    if (screen.isEmpty && recoverEstateVisually != null && !cancelled) {
      estateConfirmed = await recoverEstateVisually();
    }
    if (screen.isEmpty && !estateConfirmed && !cancelled &&
        tapEntryAccountSwitchVisually != null &&
        await tapEntryAccountSwitchVisually()) {
      return waitAfterSwitch();
    }
    if (screen.isEmpty && !estateConfirmed) return [];
    if (_isAccountPicker(screen) || _isAccountForm(screen) ||
        _isSavedAccountList(screen)) {
      return screen;
    }

    if (preferQuickBackExit &&
        _accountSwitchOnEntry(screen) == null &&
        !_isExitGameDialog(screen) &&
        !_isServerListDialog(screen) &&
        !isLoginSurface(screen) &&
        !_hasLabels(screen, ['Thông tin tài khoản', 'Đổi server']) &&
        !_hasLabels(screen, ['Thông tin người chơi', 'Cài đặt'])) {
      for (var back = 0; back < 2 && !cancelled; back++) {
        if (_isReturnToServerDialog(screen) ||
            _isExitGameDialog(screen) ||
            _isServerListDialog(screen) ||
            _accountSwitchOnEntry(screen) != null ||
            isLoginSurface(screen)) {
          break;
        }
        await systemBack();
        await Future<void>.delayed(const Duration(milliseconds: 450));
        final probed = await _waitForScreen(
          (items) =>
              _isReturnToServerDialog(items) ||
              _isExitGameDialog(items) ||
              _isServerListDialog(items) ||
              _accountSwitchOnEntry(items) != null ||
              isLoginSurface(items),
          timeout: const Duration(milliseconds: 1400),
        );
        if (probed.isNotEmpty) {
          screen = probed;
          break;
        }
      }
      if (_isExitGameDialog(screen)) {
        await tapRecognizedText(screen, 'Hủy');
        screen = await _waitForScreen(
          (items) =>
              _accountSwitchOnEntry(items) != null ||
              isLoginSurface(items) ||
              _isServerListDialog(items) ||
              _isEstateHome(items),
          timeout: const Duration(seconds: 6),
        );
      }
      if (_isServerListDialog(screen)) {
        await _dismissServerListDialog(screen);
        screen = await _waitForScreen(
          (items) =>
              _accountSwitchOnEntry(items) != null ||
              isLoginSurface(items),
          timeout: const Duration(seconds: 6),
        );
      }
    }

    if (_isReturnToServerDialog(screen)) {
      if (await tapRecognizedText(screen, 'Xác định')) {
        screen = await _waitForScreen(
          (items) =>
              _accountSwitchOnEntry(items) != null ||
              _isAccountPicker(items) ||
              _isAccountForm(items) ||
              _isSavedAccountList(items),
        );
      } else {
        await tapRecognizedText(screen, 'Hủy');
        screen = await _waitForEstate(muteNotice: muteEstateNotice);
      }
    }
    if (_isAccountPicker(screen) || _isAccountForm(screen) ||
        _isSavedAccountList(screen)) {
      return screen;
    }

    if (_accountSwitchOnEntry(screen) == null) {
      if (!_hasLabels(screen, ['Thông tin tài khoản', 'Đổi server'])) {
        if (!_hasLabels(screen, ['Thông tin người chơi', 'Cài đặt'])) {
          if (!estateConfirmed && !_isEstateHome(screen)) {
            loginIssue = _estateAvatarIssue;
            return [];
          }
          loginIssue = _estateAvatarIssue;
          avatarTapAttempt = 0;
          for (var avatarTry = 0; avatarTry < 3 && !cancelled; avatarTry++) {
            if (!await tapRecognizedAvatar()) return [];
            var foregroundMisses = 0;
            screen = await _waitForScreen(
              (items) =>
                  _hasLabels(items, ['Thông tin người chơi', 'Cài đặt']),
              timeout: const Duration(seconds: 4),
              onScanFailed: (error) {
                final detail = error.details;
                if (detail is String &&
                    detail.startsWith('GAME_NOT_FOREGROUND')) {
                  foregroundMisses++;
                }
              },
              abortWait: () => foregroundMisses >= 2,
            );
            if (_hasLabels(screen, ['Thông tin người chơi', 'Cài đặt'])) break;
            if (avatarTry >= 2) return [];
            if (foregroundMisses > 0) {
              await systemBack();
              await Future<void>.delayed(const Duration(milliseconds: 500));
              await openGame();
              final backHome = await _waitForEstate(muteNotice: muteEstateNotice);
              if (backHome.isEmpty) return [];
            }
          }
          if (!_hasLabels(screen, ['Thông tin người chơi', 'Cài đặt'])) {
            return [];
          }
        }

        if (!await tapRecognizedText(screen, 'Cài đặt')) return [];
        screen = await _waitForLabels(['Thông tin tài khoản', 'Đổi server']);
      }

      if (!await tapRecognizedText(screen, 'Đổi server')) return [];
      screen = await _waitForScreen((items) => _accountSwitchOnEntry(items) != null);
    }

    // Dismiss any blocking modal sitting ON TOP of the Vào Game / Đổi tài khoản screen
    // (e.g. "Đại nhân đã đăng nhập tại nơi khác!" or "Liên kết mạng thất bại" + "Xác nhận")
    // before tapping "Đổi tài khoản", otherwise the modal swallows every tap on Đổi tài khoản!
    bool isBlockingEntryModal(List<GameText> items) =>
        _hasLabels(items, ['Xác nhận']) &&
        items.any((i) {
          final f = foldVietnamese(i.text);
          return f.contains('noi khac') ||
              f.contains('lien ket mang') ||
              f.contains('mat ket noi') ||
              f.contains('ket noi that bai') ||
              f.contains('het phien') ||
              _networkFailRe.hasMatch(f);
        });
    for (var clearTry = 0; clearTry < 3 && !cancelled && isBlockingEntryModal(screen); clearTry++) {
      debugPrint('[TLQLG] openAccountMenu dismissing blocking entry modal');
      await tapRecognizedText(screen, 'Xác nhận');
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final refreshed = await _waitForScreen(
        (items) => !isBlockingEntryModal(items) &&
            (_accountSwitchOnEntry(items) != null ||
                isLoginSurface(items) ||
                _isVersionSplashLogin(items)),
        timeout: const Duration(seconds: 10),
      );
      if (refreshed.isNotEmpty) {
        screen = refreshed;
        if (_isVersionSplashLogin(screen)) {
          if (await tapRecognizedText(screen, 'Đăng nhập')) {
            final afterSplash = await _waitForScreen(
              (items) =>
                  !_isVersionSplashLogin(items) &&
                  (_accountSwitchOnEntry(items) != null || isLoginSurface(items)),
              timeout: const Duration(seconds: 10),
            );
            if (afterSplash.isNotEmpty) screen = afterSplash;
          }
        }
        if (isLoginSurface(screen)) return screen;
      } else {
        screen = await safeScan();
      }
    }

    final accountSwitch = _accountSwitchOnEntry(screen);
    debugPrint('[TLQLG] openAccountMenu entrySwitch=$accountSwitch');
    loginIssue = 'Không bấm được Đổi tài khoản.';
    Future<bool> tapEntrySwitch() {
      if (accountSwitch != null) {
        return gameGesture(accountSwitch.x, accountSwitch.y);
      }
      final visualSwitch = tapEntryAccountSwitchVisually;
      return visualSwitch == null ? Future<bool>.value(false) : visualSwitch();
    }
    if (!await tapEntrySwitch()) {
      return [];
    }
    final quick = await _waitForScreen(
      isLoginSurface,
      timeout: const Duration(milliseconds: 3500),
    );
    if (quick.isNotEmpty) return quick;
    if (!cancelled && tapEntryAccountSwitchVisually != null) {
      await tapEntryAccountSwitchVisually();
    } else if (!cancelled && accountSwitch != null) {
      await gameGesture(accountSwitch.x, accountSwitch.y);
    }
    return waitAfterSwitch();
  }

  bool _hasLoginProvider(List<GameText> screen, String provider) =>
      screen.any((item) => isLoginProvider(item, provider));

  bool isLoginProvider(GameText item, String provider) {
    final text = foldVietnamese(item.text);
    final p = foldVietnamese(provider);
    final label = 'dang nhap $p';
    if (text == label || text.endsWith(' $label')) return true;
    final providerPat = switch (p) {
      'google' => r'g[o0][o0a]g[l1i]?e',
      'facebook' => r'f[ao]ceb[o0]{1,2}k',
      _ => RegExp.escape(p),
    };
    return RegExp(
      '(?:^|\\s)d[aou]?n?g\\s+(?:nh|n|i)?ap\\s+$providerPat\$',
    ).hasMatch(text) ||
        RegExp(
          '(?:^|\\s)(?:(?:log\\s*in|sign\\s*in|continue)\\s+(?:with\\s+)?$providerPat|$providerPat\\s+(?:log\\s*in|sign\\s*in))\$',
        ).hasMatch(text);
  }

  bool _isAccountPicker(List<GameText> screen) =>
      _hasLoginProvider(screen, 'google') ||
      (_hasLoginProvider(screen, 'facebook') &&
          screen.any((item) {
            final f = foldVietnamese(item.text);
            return containsText(item.text, 'đăng nhập tài khoản') ||
                f.contains('game account') ||
                f.contains('account login');
          }));

  Future<List<GameText>> _waitForAccountScreen(
    String step,
    bool Function(List<GameText>) matches,
  ) async {
    final labelsSeen = <String>{};
    var frames = 0;
    var failedScans = 0;
    final failureCounts = <String, int>{};
    loginIssue = '$step.';
    final screen = await _waitForScreen((items) {
      frames++;
      if (_hasLoginProvider(items, 'facebook')) labelsSeen.add('Facebook');
      if (_hasLoginProvider(items, 'google')) labelsSeen.add('Google');
      for (final label in [
        'Vào Game', 'Đăng nhập tài khoản game', 'Quên mật khẩu',
      ]) {
        if (_hasLabels(items, [label])) labelsSeen.add(label);
      }
      if (items.any(_isAccountRowTime)) labelsSeen.add('Thời gian đăng nhập');
      if (_accountSwitchOnEntry(items) != null) labelsSeen.add('Đổi tài khoản');
      return matches(items);
    }, onScanFailed: (error) {
      failedScans++;
      final detail = error.details;
      if (detail is String &&
          RegExp(r'^(?:CAPTURE_UNSUPPORTED|CAPTURE_BITMAP_FAILED|TEXT_RECOGNITION_FAILED|GAME_NOT_FOREGROUND_(?:BEFORE_CAPTURE|AFTER_CAPTURE|AFTER_OCR)|ANDROID_SCREENSHOT_ERROR_\d+)$')
              .hasMatch(detail)) {
        failureCounts.update(detail, (count) => count + 1, ifAbsent: () => 1);
      } else {
        failureCounts.update('không có mã', (count) => count + 1,
            ifAbsent: () => 1);
      }
    });
    if (screen.isEmpty && !cancelled) {
      final seen = labelsSeen.isEmpty ? 'không có nhãn mốc' : labelsSeen.join(', ');
      final counts = failureCounts.entries.map((entry) =>
          '${entry.key} × ${entry.value}').join(', ');
      loginIssue = '$step. OCR trong $frames khung hình: $seen. '
          'Lượt quét lỗi: $failedScans${counts.isEmpty ? '' : ' ($counts)' }.';
    }
    return screen;
  }

  bool _isRecoveryLinkText(String raw) {
    final f = foldVietnamese(raw);
    return containsText(raw, 'quên mật khẩu') ||
        f.contains('forgot password') ||
        f.contains('forget password') ||
        f.contains('forgot pass') ||
        f.contains('reset password');
  }

  bool _isAccountFormTitleText(String raw) {
    final f = foldVietnamese(raw);
    return matchesText(raw, 'đăng nhập tài khoản game') ||
        f == 'game account login' ||
        f == 'account login' ||
        f == 'game login';
  }

  // The recovery link identifies a candidate form. The next step checks
  // the dropdown arrow or the foreground submit button before tapping.
  bool _isAccountForm(List<GameText> screen) =>
      _hasLabels(screen, ['Quên mật khẩu']) ||
      screen.any((item) => _isRecoveryLinkText(item.text)) ||
      (screen.any((item) => _isAccountFormTitleText(item.text)) &&
          screen.any((item) {
            final f = foldVietnamese(item.text);
            return f == 'login' || f == 'log in' || f == 'sign in' || f == 'sign up';
          }));

  bool _isAccountRowTime(GameText item) {
    final folded = foldVietnamese(item.text);
    return folded.startsWith('thoi gian dang nhap') ||
        RegExp(r'^th[oi0-9a-z]{0,2}i?\s+[a-z]{3,4}\s+d[ao]ng\s+nh[a-z]{1,4}\b')
            .hasMatch(folded) ||
        folded.startsWith('last login') ||
        RegExp(r'^l[ao]st\s*l[o0]g[il1]n\b').hasMatch(folded);
  }

  bool _isSavedAccountList(List<GameText> screen) {
    final times = screen.where(_isAccountRowTime);
    return times.isNotEmpty;
  }

  ({double x, double y})? _accountSwitchOnEntry(List<GameText> screen) {
    final pattern = RegExp(r'^doi\s*tai\s*khoan[\s:›»>]*$');
    final candidates = screen.where((item) {
      final text = foldVietnamese(item.text);
      if (pattern.hasMatch(text)) return true;
      if (text != 'doi' && text != 'doi tai') return false;
      return screen.any((next) =>
          (next.y - item.y).abs() <= item.height &&
          next.x > item.right && next.x - item.right <= 5 * item.height &&
          pattern.hasMatch('$text ${foldVietnamese(next.text)}'));
    });
    if (candidates.length == 1) {
      final accountSwitch = candidates.single;
      // The server control also identifies the entry page if OCR misses Vào Game.
      final entryControls = screen.where((item) {
        final label = foldVietnamese(item.text);
        return item.y < accountSwitch.y && item.x > accountSwitch.x &&
            (label == 'vao game' || label.contains('doi server'));
      });
      if (entryControls.isNotEmpty) return (x: accountSwitch.x, y: accountSwitch.y);
    }
    if (candidates.isNotEmpty) return null;

    // On the entry page, the two bottom links sit on opposite sides.
    final enter = screen.where((item) => matchesText(item.text, 'vào game'));
    final support = screen.where((item) =>
        containsText(item.text, 'liên hệ cskh'));
    if (enter.length != 1 || support.length != 1) return null;
    final button = enter.single;
    final link = support.single;
    final hasServerControl = screen.any((item) =>
        item.y < button.y && item.x > button.x &&
        containsText(item.text, 'đổi server'));
    final x = 2 * button.x - link.x;
    if (!hasServerControl || link.y <= button.y ||
        link.x <= button.x || x <= 0) {
      return null;
    }
    return (x: x, y: link.y);
  }

  String _canonicalAccount(String text) => foldVietnamese(text)
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('0', 'o')
      .replaceAll('1', 'l')
      .replaceAll('i', 'l');

  List<GameText> _matchUsernameItems(
    Iterable<GameText> items,
    String username, {
    bool allowBoxClip = false,
  }) {
    final target = username.trim();
    final exact = items.where((item) => item.text.trim() == target).toList();
    if (exact.isNotEmpty) return exact;
    final normTarget = normalize(target);
    final caseRows = items.where((item) => normalize(item.text) == normTarget).toList();
    if (caseRows.isNotEmpty) return caseRows;
    final canonTarget = _canonicalAccount(target);
    String stripBoxIconPrefix(String raw) => raw
        .trim()
        .replaceFirst(RegExp(r'^[0-9&@oOsSbBqQgG•·|]+\s+'), '')
        .replaceFirst(RegExp(r'\s+[vV<>^]$'), '');
    final canonRows = items.where((item) {
      if (_canonicalAccount(item.text) == canonTarget) return true;
      if (!allowBoxClip) return false;
      final stripped = _canonicalAccount(stripBoxIconPrefix(item.text));
      if (stripped == canonTarget) return true;
      // Handle person icon glued directly onto username without space (e.g. "Snhilaz206", "8anhthi").
      final rawCanon = _canonicalAccount(item.text);
      if (rawCanon.length == canonTarget.length + 1 &&
          rawCanon.endsWith(canonTarget) &&
          RegExp(r'^[28sobqg]').hasMatch(rawCanon)) {
        return true;
      }
      return false;
    }).toList();
    if (canonRows.isNotEmpty) return canonRows;
    final atIdx = normTarget.indexOf('@');
    final emailLocal = atIdx > 0 ? normTarget.substring(0, atIdx) : '';
    final emailDomain = atIdx > 0 ? normTarget.substring(atIdx) : '';
    final canonEmailLocal = _canonicalAccount(emailLocal);
    return items.where((item) {
      final raw = normalize(allowBoxClip ? stripBoxIconPrefix(item.text) : item.text);
      final hasEllipsis =
          raw.endsWith('.') || raw.endsWith('…');
      if (!hasEllipsis && !allowBoxClip) return false;
      final prefix = raw.replaceFirst(RegExp(r'(?:\.+|…)+$'), '').trim();
      final compact = prefix.replaceAll(RegExp(r'\s+'), '');
      final minLen = hasEllipsis ? 8 : 10;
      if (compact.length < minLen) return false;
      if (normTarget.startsWith(compact) ||
          canonTarget.startsWith(_canonicalAccount(compact))) {
        return true;
      }
      // Handle horizontally scrolled long emails inside the login input box
      // (e.g. "ran03136@gmail.com" for "minhtran03136@gmail.com").
      if (allowBoxClip &&
          compact.length >= 10 &&
          (normTarget.endsWith(compact) ||
              canonTarget.endsWith(_canonicalAccount(compact)))) {
        return true;
      }
      // On FHD+ screens the login input box clips long emails right at '@' and
      // ML Kit OCR often reads the trailing '@' as 'a', '@@', ' a', or 'q'
      // (e.g. "& dangnga766729a" for "dangnga766729@gmail.com").
      if (allowBoxClip && emailLocal.length >= 8) {
        final canonCompact = _canonicalAccount(compact);
        if (compact.startsWith(emailLocal)) {
          final rem = compact.substring(emailLocal.length);
          if (rem.isEmpty ||
              RegExp(r'^[@a0oq©®&\.]{1,2}$').hasMatch(rem) ||
              emailDomain.startsWith(rem) ||
              emailDomain.startsWith('@$rem')) {
            return true;
          }
        } else if (canonCompact.startsWith(canonEmailLocal)) {
          final rem = canonCompact.substring(canonEmailLocal.length);
          if (rem.isEmpty ||
              RegExp(r'^[@aoq©®&\.]{1,2}$').hasMatch(rem) ||
              _canonicalAccount(emailDomain).startsWith(rem)) {
            return true;
          }
        }
      }
      return false;
    }).toList();
  }

  Future<TaskOutcome> loginSavedProfile(
    AccountProfile profile, {
    required Future<bool> Function() tapAvatar,
    required Future<bool> Function(List<GameText>) tapGameLoginButton,
    required Future<bool> Function(List<GameText>) tapSavedAccountsArrow,
    Future<bool> Function(GameText)? muteEstateNotice,
    Future<bool> Function()? recoverEstateVisually,
    Future<bool> Function()? tapEntryAccountSwitchVisually,
    Future<bool> Function(GameText)? tapVerifiedVisualSubmit,
    Future<bool> Function()? closePlayerSettings,
    Future<bool> Function()? tapGameBack,
    Future<bool> Function()? recoverToEstate,
    bool preferQuickBackExit = false,
  }) async {
    loginIssue = null;
    var form = await openAccountMenu(
      tapRecognizedAvatar: tapAvatar,
      muteEstateNotice: muteEstateNotice,
      recoverEstateVisually: recoverEstateVisually,
      tapEntryAccountSwitchVisually: tapEntryAccountSwitchVisually,
      recoverToEstate: recoverToEstate,
      preferQuickBackExit: preferQuickBackExit,
    );
    // Only fall through to visual arrow probe when form.isEmpty is plausibly an
    // OCR-missed login form (not a known non-login-form failure like estate avatar/notice).
    final nonLoginFormFailure = loginIssue != null &&
        !loginIssue!.startsWith('Sau khi bấm Đổi tài khoản');
    if (cancelled || (form.isEmpty && nonLoginFormFailure)) {
      return _uncertainOutcome;
    }
    // The form can already be visible when entry OCR times out. The arrow
    // handler verifies both controls on one frame when given no OCR labels.
    if (form.isNotEmpty && !_isAccountForm(form) && !_isSavedAccountList(form)) {
      loginIssue = 'Đã nhận ra hàng Google trong hộp chọn. '
          'Không xác nhận hoặc bấm được nút xanh Đăng nhập tài khoản game.';
      if (!await tapGameLoginButton(form)) return _uncertainOutcome;
      form = await _waitForAccountScreen(
        'Sau khi bấm nút xanh, chờ biểu mẫu Đăng nhập tài khoản game',
        (items) => _isAccountForm(items) || _isSavedAccountList(items),
      );
    }

    Iterable<GameText> matchingUsernames(List<GameText> items) =>
        _matchUsernameItems(
          items.where(
            (item) {
              final f = foldVietnamese(item.text);
              return !_isAccountFormTitleText(item.text) &&
                  !matchesText(item.text, 'đăng nhập') &&
                  !_isRecoveryLinkText(item.text) &&
                  !matchesText(item.text, 'đăng ký') &&
                  f != 'login' &&
                  f != 'log in' &&
                  f != 'sign in' &&
                  f != 'sign up' &&
                  f != 'register';
            },
          ),
          profile.username,
          allowBoxClip: true,
        );

    // Fast-path: if the target profile is ALREADY selected in the login form input box,
    // skip opening & scrolling the saved-account dropdown!
    final alreadyFilled = _isAccountForm(form) &&
        !form.any(_isAccountRowTime) &&
        matchingUsernames(form).length == 1;

    List<GameText> selected;
    if (alreadyFilled) {
      selected = form;
    } else {
      if (!_isSavedAccountList(form)) {
        if (form.isNotEmpty) {
          loginIssue = 'Đã nhận ra biểu mẫu đăng nhập. '
              'Không bấm được mũi tên danh sách tài khoản đã lưu.';
        }
        if (!await tapSavedAccountsArrow(form)) {
          loginIssue ??= 'Không mở được mục Đổi tài khoản trên màn hình game.';
          return _uncertainOutcome;
        }
      }
      loginIssue = 'Không tìm thấy tài khoản trong danh sách đã lưu của game.';
      if (!await selectSavedAccount(profile)) {
        return _uncertainOutcome;
      }

      loginIssue = 'Chưa đọc được đúng tên tài khoản trong ô đăng nhập sau khi chọn.';
      selected = await _waitForScreen((items) =>
          matchingUsernames(items).length == 1 &&
          !items.any(_isAccountRowTime) &&
          (_isAccountForm(items) || tapVerifiedVisualSubmit != null));
      if (selected.isEmpty) return _uncertainOutcome;
    }

    loginIssue = 'Đã đọc đúng tên tài khoản nhưng chưa xác nhận được nút Đăng nhập.';
    if (!await tapAccountFormSubmit(selected) &&
        (tapVerifiedVisualSubmit == null ||
         !await tapVerifiedVisualSubmit(matchingUsernames(selected).single))) {
      return _uncertainOutcome;
    }
    loginIssue = 'Không chọn hoặc xác minh được server trước khi vào game.';
    if (!await selectServerAndEnter(profile, tapGameBack: tapGameBack)) {
      return _uncertainOutcome;
    }

    loginIssue = 'Đã bấm Vào Game nhưng chưa nhận diện được giao diện Phủ trạch.';
    final home = await _waitForEstate(muteNotice: muteEstateNotice);
    if (cancelled ||
        (home.isEmpty &&
            (recoverEstateVisually == null || !await recoverEstateVisually()))) {
      return _uncertainOutcome;
    }
    loginIssue = null;
    return TaskOutcome.completed;
  }

  bool _isEstateNotice(List<GameText> screen) {
    if (_hasLabels(screen, ['Thư tín']) || _hasLabels(screen, ['Nội dung thư'])) {
      return false;
    }
    final title = _hasLabels(screen, ['Thông Báo']) ||
        screen.any((item) {
          final f = foldVietnamese(item.text);
          return f == 'thong bao he thong' ||
              f == 'thong bao cap nhat' ||
              f == 'thong bao bao tri' ||
              f == 'thong bao hoat dong';
        });
    final subtitle = _hasLabels(screen, ['Hoạt Động Đặc Biệt']) ||
        screen.any((item) {
          final f = foldVietnamese(item.text);
          return f.contains('thoi gian mo khoa') ||
              f.contains('chi tiet hoat dong') ||
              f.contains('noi dung thong bao') ||
              f.contains('hoat dong chieu mo') ||
              f.contains('lien dong');
        });
    final mute = screen.any(_isEstateMuteLabel);
    final dismissBtn = _hasLabels(screen, ['Xác nhận']) ||
        _hasLabels(screen, ['Đóng']) ||
        _hasLabels(screen, ['Đã hiểu']);
    return (title && (subtitle || mute || dismissBtn || _hasLabels(screen, ['Xuất Phủ']))) ||
        (subtitle && (mute || _hasLabels(screen, ['Xuất Phủ']))) ||
        mute;
  }

  bool _isEstateReminder(List<GameText> screen) =>
      !_hasLabels(screen, ['Đang tải']) &&
      !_isEstateNotice(screen) &&
      !_isPrisonRenownReminder(screen) &&
      !_isFortuneDisableConfirm(screen) &&
      !_isSessionReconnectDialog(screen) &&
      !_isNetworkRetryDialog(screen) &&
      !_isReturnToServerDialog(screen) &&
      !_isExitGameDialog(screen) &&
      !_hasLabels(screen, ['Xác nhận']) &&
      !_hasLabels(screen, ['Hủy']) &&
      !_hasLabels(screen, ['Đến Ải']) &&
      (screen.any(
            (item) =>
                !item.text.contains(':') && matchesText(item.text, 'nhắc nhở'),
          ) ||
          screen.any(
            (item) =>
                containsText(item.text, 'chuong kinh') ||
                containsText(item.text, 'ky nay sap ket thuc') ||
                containsText(item.text, 'dem nguoc ket thuc'),
          ));

  bool _isFortunePacket(List<GameText> screen) =>
      !_hasLabels(screen, ['BXH Server']) &&
      !_hasLabels(screen, ['BXH Liên Server']) &&
      !_hasLabels(screen, ['Tên người chơi']) &&
      !_hasLabels(screen, ['Bảng Thế Lực']) &&
      (_hasLabels(screen, ['Bát Phương Lai Tài']) ||
          screen.any((item) => containsText(item.text, 'tiền ít, vừa đủ giả giàu')) ||
          screen.any((item) => containsText(item.text, 'hôm nay sẽ không nhận thêm nữa')));

  bool _isFortuneDisableConfirm(List<GameText> screen) =>
      _hasLabels(screen, ['Hủy', 'Xác nhận']) &&
      screen.any((item) => containsText(item.text, 'không nhận thưởng thần tài'));

  static final RegExp _networkFailRe = RegExp(
    r'l[ie]+n\s*ket\s*m[a-z]{1,4}\s*that\s*ba[il]?|test\s*m[a-z]{2,4}g?',
  );

  bool _isSessionReconnectDialog(List<GameText> screen) =>
      _hasLabels(screen, ['Xác nhận']) &&
      screen.any((item) =>
          containsText(item.text, 'noi khac') ||
          containsText(item.text, 'mạng của đại nhân không tốt') ||
          containsText(item.text, 'kết nối mạng thất bại') ||
          containsText(item.text, 'hãy đăng nhập lại') ||
          containsText(item.text, 'đăng nhập lại game') ||
          containsText(item.text, 'vui lòng đăng nhập lại'));

  bool _isVersionChangelog(List<GameText> screen) => screen.any(
        (item) =>
            containsText(item.text, 'noi dung phien ban') ||
            containsText(item.text, 'noi dung dieu chinh') ||
            containsText(item.text, 'sau khi doc tat ca noi dung') ||
            containsText(item.text, 'diem lanh troi ban'),
      );

  bool _isNetworkRetryDialog(List<GameText> screen) =>
      _hasLabels(screen, ['Xác nhận']) &&
      screen.any((item) {
        final f = foldVietnamese(item.text);
        return containsText(item.text, 'liên kết mạng thất bại') ||
            containsText(item.text, 'test mạng') ||
            _networkFailRe.hasMatch(f);
      });

  bool _isEstateMuteLabel(GameText item) {
    final f = foldVietnamese(item.text);
    return matchesText(item.text, 'hôm nay không nhắc lại') ||
        f.contains('hom nay khong nhac lai') ||
        f.contains('ngay sau nhac lai');
  }

  bool _isReturnToServerDialog(List<GameText> screen) =>
      _hasLabels(screen, ['Hủy']) &&
      screen.any(
        (item) => containsText(item.text, 'tro ve giao dien chon server'),
      );

  bool _isExitGameDialog(List<GameText> screen) =>
      _hasLabels(screen, ['Hủy']) &&
      screen.any(
        (item) => containsText(item.text, 'muon thoat game'),
      );

  bool _isServerListDialog(List<GameText> screen) =>
      _hasLabels(screen, ['Danh sách Server']);

  Future<bool> _dismissServerListDialog(List<GameText> screen) async {
    final headers = _resolveLabelMatches(screen, 'Danh sách Server')
      ..sort((a, b) => a.item.y.compareTo(b.item.y));
    if (headers.isEmpty) return false;
    final header = headers.last.item;
    final width = header.x * 2;
    return gameGesture(
      width * 0.923,
      header.y + header.height * 0.35,
    );
  }

  bool _isEstateHome(List<GameText> screen) {
    if (screen.isEmpty) return false;
    final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;
    final hasXuatPhu = _hasLabels(screen, ['Xuất Phủ']);
    final hasTopFuBanHeader = _resolveLabelMatches(screen, 'Phụ Bản')
        .any((m) => m.item.y < screenH * 0.16);
    final hasTopShopHeader = _resolveLabelMatches(screen, 'Cửa Tiệm')
        .any((m) => m.item.y < screenH * 0.16);
    if (_hasLabels(screen, ['Đang tải']) ||
        _isReturnToServerDialog(screen) ||
        _isExitGameDialog(screen) ||
        _isServerListDialog(screen) ||
        _isVersionChangelog(screen) ||
        _isEstateNotice(screen) ||
        _isEstateReminder(screen) ||
        _isFortunePacket(screen) ||
        _isFortuneDisableConfirm(screen) ||
        _isSessionReconnectDialog(screen) ||
        _isNetworkRetryDialog(screen) ||
        _hasLabels(screen, ['Về Phủ']) ||
        _hasLabels(screen, ['Thư tín']) ||
        _hasLabels(screen, ['Nội dung thư']) ||
        _hasLabels(screen, ['Thông tin người chơi']) ||
        _hasLabels(screen, ['Thông tin tài khoản']) ||
        _hasLabels(screen, ['Chọn Môn Khách']) ||
        hasTopFuBanHeader ||
        hasTopShopHeader ||
        screen.any((item) {
          final f = foldVietnamese(item.text);
          return containsText(item.text, 'xem quang cao') ||
              matchesText(item.text, 'nội các') ||
              matchesText(item.text, 'triều hội') ||
              matchesText(item.text, 'quán trà vui vẻ') ||
              matchesText(item.text, 'yến tiệc') ||
              matchesText(item.text, 'lăng yên các') ||
              // Phụ Bản sub-screen cues
              containsText(item.text, 'tranh doat tai nguyen') ||
              containsText(item.text, 'nhat ky duong thien') ||
              containsText(item.text, 'phong ngu dich') ||
              containsText(item.text, 'cuu tu doat dich') ||
              containsText(item.text, 'tam phien') ||
              containsText(item.text, 'chien truong') ||
              // Môn Khách sub-screen cues
              containsText(item.text, 'chi tiet mon khach') ||
              containsText(item.text, 'ds mon khach') ||
              containsText(item.text, 'mk hien tai') ||
              // Ải sub-screen cues
              containsText(item.text, 'tuan tra') ||
              containsText(item.text, 'dau nhanh') ||
              containsText(item.text, 'ton that linh') ||
              // Thường Ngày / Phúc Lợi sub-screen cues
              containsText(item.text, 'nv hang ngay') ||
              containsText(item.text, 'nv thanh tuu') ||
              containsText(item.text, 'do soi noi') ||
              (containsText(item.text, 'hoat dong phuc loi') &&
                  (item.y < screenH * 0.18 || !hasXuatPhu)) ||
              containsText(item.text, 'thuong han gio') ||
              containsText(item.text, 'diem danh') ||
              // Session conflict / network error cues
              containsText(item.text, 'noi khac') ||
              containsText(item.text, 'lien ket mang that bai') ||
              _networkFailRe.hasMatch(f);
        })) {
      return false;
    }
    if (hasXuatPhu &&
        screen.any((item) => containsText(item.text, 'phủ trạch'))) {
      return true;
    }
    const estateCues = [
      'Sư gia',
      'Sư Ga',
      'Hoa An',
      'Tri Kỷ',
      'Hài Nhi',
      'Kỳ Trân Các',
      'Tiểu Sư Gia',
      'Hòm Thư',
      'Đạo Cụ',
      'chờ xử lý',
      'gió lớn rồi',
      'chính vụ đợi',
      'tăng cấp môn khách',
    ];
    final hasEstateCue = estateCues.any(
      (cue) => screen.any((item) => containsText(item.text, cue)),
    );
    const footerLabels = [
      'Môn Khách',
      'Phủ Trạch',
      'Kinh Thành',
      'Phụ Bản',
      'Cửa Tiệm',
    ];
    final matchedTabs = <String, List<GameText>>{
      for (final tab in footerLabels)
        tab: _resolveLabelMatches(screen, tab).map((m) => m.item).toList(),
    };
    final anchors = matchedTabs.values.expand((v) => v).toList();
    final footerBandMatch = anchors.any((anchor) =>
        matchedTabs.entries
            .where((e) => e.value.any(
                  (item) => (item.y - anchor.y).abs() <= 2 * anchor.height,
                ))
            .length >=
        (hasXuatPhu || _hasLabels(screen, ['Phủ Trạch']) ? 3 : 4));
    if (footerBandMatch && (hasXuatPhu || hasEstateCue)) return true;
    final hasMergedFooter = screen.any((item) =>
        containsText(item.text, 'môn khách') &&
        containsText(item.text, 'phủ trạch'));
    return (hasMergedFooter ||
            _hasLabels(screen, ['Môn Khách', 'Phủ Trạch', 'Kinh Thành'])) &&
        hasEstateCue;
  }

  Future<List<GameText>> _waitForEstate({
    List<GameText>? initial,
    Future<bool> Function(GameText)? muteNotice,
  }) async {
    bool estate(List<GameText> items) => _isEstateHome(items);
    bool estateOrPopup(List<GameText> items) =>
        estate(items) ||
        _isVersionChangelog(items) ||
        _isEstateNotice(items) ||
        _isEstateReminder(items) ||
        _isFortunePacket(items) ||
        _isFortuneDisableConfirm(items);
    var screen = initial ??
        await _waitForScreen(
          estateOrPopup,
          timeout: const Duration(seconds: 24),
        );
    // Several version slides, notices, reminders, or Thần Tài packets can be queued.
    for (var attempt = 0;
        !cancelled &&
            (_isVersionChangelog(screen) ||
                _isEstateNotice(screen) ||
                _isEstateReminder(screen) ||
                _isFortunePacket(screen) ||
                _isFortuneDisableConfirm(screen));
        attempt++) {
      if (attempt >= 18) {
        loginIssue = 'Đã vào Phủ trạch nhưng chưa đóng được hộp Thông Báo.';
        return [];
      }
      if (_isVersionChangelog(screen)) {
        loginIssue = 'Đang lướt bảng Nội dung phiên bản để vào game.';
        final finishBtn = screen.where((item) {
          return matchesText(item.text, 'Vào Game') ||
              matchesText(item.text, 'Nhận thưởng') ||
              matchesText(item.text, 'Nhận') ||
              matchesText(item.text, 'Xác nhận');
        }).firstOrNull;
        if (finishBtn != null) {
          if (!await gameGesture(finishBtn.x, finishBtn.y)) return [];
          await Future<void>.delayed(const Duration(milliseconds: 650));
          screen = await _waitForScreen(estateOrPopup);
          continue;
        }
        final exit = screen
            .where((item) => matchesText(item.text, 'xuất phủ'))
            .firstOrNull;
        final banner = screen
            .where((item) =>
                containsText(item.text, 'noi dung phien ban') ||
                containsText(item.text, 'noi dung dieu chinh') ||
                containsText(item.text, 'diem lanh troi ban'))
            .firstOrNull;
        final prompt = screen
            .where(
              (item) => containsText(item.text, 'sau khi doc tat ca noi dung'),
            )
            .firstOrNull;
        final maxR = screen.isEmpty
            ? 720.0
            : screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final maxY = screen.isEmpty
            ? 1600.0
            : screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
        final width = exit != null && exit.right > 0
            ? exit.right * 1.02
            : (prompt != null && prompt.x > 0
                  ? prompt.x * 2
                  : (banner != null && banner.x > 0
                        ? banner.x * 2
                        : (maxR > 540 ? maxR : 720.0)));
        final estH = maxY > 1200 ? maxY * 1.06 : width * 2.16;
        final arrowY = prompt != null
            ? prompt.y - width * 0.75
            : (banner != null ? banner.y + width * 0.62 : width * 1.16);
        // Handle both horizontal version slides and vertical scrollable "Nội Dung Điều Chỉnh" notices,
        // plus top-right close X fallback so a changelog modal can never block login.
        final bool advanced;
        if (attempt % 4 == 0) {
          advanced = await gameGesture(width * 0.965, arrowY);
        } else if (attempt % 4 == 1) {
          advanced = await gameGesture(
            width * 0.50,
            estH * 0.72,
            endX: width * 0.50,
            endY: estH * 0.34,
            durationMs: 360,
          );
        } else if (attempt % 4 == 2) {
          advanced = await gameGesture(
            width * 0.82,
            arrowY,
            endX: width * 0.18,
            endY: arrowY,
            durationMs: 320,
          );
        } else {
          final closeY = banner != null
              ? (banner.y - width * 0.28).clamp(estH * 0.16, estH * 0.30)
              : estH * 0.225;
          advanced = await gameGesture(width * 0.905, closeY);
        }
        if (!advanced) return [];
        await Future<void>.delayed(const Duration(milliseconds: 500));
        screen = await _waitForScreen(estateOrPopup);
        continue;
      }
      if (_isFortuneDisableConfirm(screen)) {
        if (!await tapRecognizedText(screen, 'Hủy')) return [];
        await Future<void>.delayed(const Duration(milliseconds: 500));
        screen = await _waitForScreen(estateOrPopup);
        continue;
      }
      if (_isFortunePacket(screen)) {
        // Never tick "Hôm nay sẽ không nhận thêm nữa"; tap the red packet to claim KNB.
        final packet = screen
            .where((item) => matchesText(item.text, 'bát phương lai tài'))
            .firstOrNull ??
            screen
                .where((item) => containsText(item.text, 'tiền ít'))
                .firstOrNull;
        if (packet == null || !await gameGesture(packet.x, packet.y)) {
          return [];
        }
        await Future<void>.delayed(const Duration(milliseconds: 650));
        screen = await _waitForScreen(estateOrPopup);
        continue;
      }
      if (_isEstateReminder(screen)) {
        loginIssue = 'Đang chạm vùng trống để đóng bảng Nhắc nhở.';
        final anchor = screen
                .where((item) => matchesText(item.text, 'nhắc nhở'))
                .firstOrNull ??
            screen.firstWhere(
              (item) =>
                  containsText(item.text, 'chuong kinh') ||
                  containsText(item.text, 'ky nay sap ket thuc') ||
                  containsText(item.text, 'dem nguoc ket thuc'),
            );
        final exit = screen
            .where((item) => matchesText(item.text, 'xuất phủ'))
            .firstOrNull;
        final maxRight =
            screen.map((item) => item.right).reduce((a, b) => a > b ? a : b);
        final width = exit != null && exit.right > 0
            ? exit.right * 1.02
            : (anchor.x > maxRight * 0.35 ? anchor.x * 2 : maxRight);
        final tapX = width > 0 ? width * 0.55 : anchor.x;
        final tapY = exit != null && anchor.y > exit.y
            ? exit.y + (anchor.y - exit.y) * 0.72
            : (anchor.y > 220 ? anchor.y * 0.78 : anchor.y + 180);
        if (!await gameGesture(tapX, tapY)) return [];
        await Future<void>.delayed(const Duration(milliseconds: 550));
        screen = await _waitForScreen(estateOrPopup);
        continue;
      }

      loginIssue = 'Đã vào Phủ trạch nhưng chưa đóng được hộp Thông Báo.';
      final title = screen.where((item) {
        final f = foldVietnamese(item.text);
        return matchesText(item.text, 'thông báo') ||
            f == 'thong bao he thong' ||
            f == 'thong bao cap nhat' ||
            f == 'thong bao bao tri' ||
            f == 'thong bao hoat dong';
      }).firstOrNull;
      final subtitle = screen.where((item) =>
          matchesText(item.text, 'hoạt động đặc biệt')).firstOrNull;
      final exit = screen.where((item) => matchesText(item.text, 'xuất phủ')).firstOrNull;
      final mute = screen.where(_isEstateMuteLabel).firstOrNull;
      final header = subtitle ?? title;
      if (header == null) {
        // Promotional event banner ("3 ngày sau nhắc lại" / "Thời gian mở khóa") without "Thông Báo" header.
        if (mute != null && muteNotice != null) {
          await muteNotice(mute);
        }
        final maxR = screen.isNotEmpty
            ? screen.map((e) => e.right).reduce((a, b) => a > b ? a : b)
            : 720.0;
        final width = exit != null && exit.right > 0
            ? exit.right * 1.02
            : (maxR > 480 ? maxR : 720.0);
        final maxY = screen.isNotEmpty
            ? screen.map((e) => e.y).reduce((a, b) => a > b ? a : b)
            : 1600.0;
        final closeX = exit?.x ?? (mute != null ? mute.right * 1.035 : width * 0.905);
        final closeY = mute != null ? mute.y * 0.318 : maxY * 0.265;
        if (!await gameGesture(closeX, closeY)) return [];
        await Future<void>.delayed(const Duration(milliseconds: 650));
        screen = await _waitForScreen(estateOrPopup);
        continue;
      }
      final scopedMute = screen.where((item) =>
          _isEstateMuteLabel(item) && item.y > header.y).firstOrNull;
      if (scopedMute != null && muteNotice != null) {
        loginIssue = 'Chưa xác nhận được ô Hôm nay không nhắc lại.';
        if (!await muteNotice(scopedMute)) return [];
      }
      if (subtitle == null && scopedMute == null) {
        // Generic opening "Thông Báo" modal with confirm/close button or top-right X.
        if (_hasLabels(screen, ['Xác nhận'])) {
          if (!await tapRecognizedText(screen, 'Xác nhận')) return [];
          await Future<void>.delayed(const Duration(milliseconds: 600));
          screen = await _waitForScreen(estateOrPopup);
          continue;
        }
        if (_hasLabels(screen, ['Đóng'])) {
          if (!await tapRecognizedText(screen, 'Đóng')) return [];
          await Future<void>.delayed(const Duration(milliseconds: 600));
          screen = await _waitForScreen(estateOrPopup);
          continue;
        }
        if (_hasLabels(screen, ['Đã hiểu'])) {
          if (!await tapRecognizedText(screen, 'Đã hiểu')) return [];
          await Future<void>.delayed(const Duration(milliseconds: 600));
          screen = await _waitForScreen(estateOrPopup);
          continue;
        }
      }
      final maxR = screen.isNotEmpty
          ? screen.map((e) => e.right).reduce((a, b) => a > b ? a : b)
          : 720.0;
      final fallbackWidth = exit != null && exit.right > 0
          ? exit.right * 1.02
          : (maxR > 480 ? maxR : 720.0);
      final x = exit?.x ??
          (scopedMute != null
              ? scopedMute.right - 1.3 * scopedMute.height
              : fallbackWidth * 0.905);
      if (x <= header.x || (exit != null && exit.y >= header.y)) {
        return [];
      }

      // The notice's X is at the upper right, aligned with header or just below subtitle.
      final y = subtitle == null
          ? (scopedMute != null
              ? header.y + 1.8 * header.height
              : header.y)
          : subtitle.y + (title != null && subtitle.y > title.y
              ? (subtitle.y - title.y) * 0.24
              : subtitle.height * 0.55);
      loginIssue = 'Đã vào Phủ trạch nhưng chưa đóng được hộp Thông Báo.';
      if (!await gameGesture(x, y)) return [];
      await Future<void>.delayed(const Duration(milliseconds: 650));
      screen = await _waitForScreen(estateOrPopup);
    }
    if (!cancelled && estate(screen)) {
      loginIssue = null;
      return screen;
    }
    return [];
  }

  Future<bool> tapAccountFormSubmit(List<GameText> screen) async {
    if (!_isAccountForm(screen)) return false;
    final recovery = screen.where(
      (item) => _isRecoveryLinkText(item.text),
    ).singleOrNull;
    final isMergedRow = recovery != null &&
        (containsText(recovery.text, 'đăng ký') ||
            foldVietnamese(recovery.text).contains('sign up') ||
            foldVietnamese(recovery.text).contains('register'));
    final buttons = screen.where((item) {
      final folded = foldVietnamese(item.text);
      final isSubmitLabel = matchesText(item.text, 'đăng nhập') ||
          RegExp(r'^d?a+ng\s*nhap$').hasMatch(folded) ||
          folded == 'login' ||
          folded == 'log in' ||
          folded == 'sign in';
      if (!isSubmitLabel) return false;
      if (recovery != null) {
        if (item.y <= recovery.y) return false;
        return isMergedRow
            ? (item.x >= recovery.left && item.x <= recovery.right)
            : item.x < recovery.x;
      }
      return true;
    }).toList()
      ..sort((a, b) => a.y.compareTo(b.y));
    if (buttons.isEmpty) return false;
    final button = buttons.first;
    if ((recovery != null && button.y - recovery.y > 7.5 * recovery.height) ||
        (buttons.length > 1 && buttons[1].y - button.y <= button.height)) {
      return false;
    }
    return gameGesture(button.x, button.y);
  }

  TaskOutcome get _uncertainOutcome =>
      cancelled ? TaskOutcome.interrupted : TaskOutcome.uncertain;

  Future<TaskExecution> collectImperialCourtReward({
    required Future<bool> Function() tapGameBack,
  }) async {
    Future<TaskExecution> failAndExit(int attempts) async {
      for (var i = 0; i < 3 && !cancelled; i++) {
        final cur = await safeScan();
        if (_isEstateHome(cur) ||
            (stayInCity && _hasLabels(cur, ['Về Phủ', 'Kinh Thành']))) {
          break;
        }
        if (_hasLabels(cur, ['Thoát'])) {
          await tapRecognizedText(cur, 'Thoát');
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        if (_hasLabels(cur, ['Về Phủ', 'Kinh Thành'])) {
          if (!stayInCity) {
            await tapRecognizedText(cur, 'Về Phủ');
            await _waitForScreen(_isEstateHome, timeout: const Duration(seconds: 4));
          }
          break;
        }
        await tapGameBack();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      return (outcome: _uncertainOutcome, confirmedAttempts: attempts);
    }

    if (!await _openCityTask(
      'Hoàng Cung',
      aliases: const ['Hoàng cung', 'Hoang Cung'],
    )) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }

    const courtHalls = [
      'Khai Hoàng',
      'Điện Kim Loan',
      'Điện Thái Hòa',
      'Điện Càn Thanh',
      'Điện Dưỡng Tâm',
    ];
    bool isCourtOverview(List<GameText> items) {
      final hasHallCue = courtHalls.any((h) => _hasLabels(items, [h])) ||
          _hasLabels(items, ['Thành Tựu']) ||
          items.any((i) => containsText(i.text, 'hoang de'));
      if (_hasLabels(items, ['Thoát']) && hasHallCue) return true;
      final hallHits = courtHalls.where((h) => _hasLabels(items, [h])).length;
      return hallHits >= 2;
    }

    final court = await _waitForScreen(isCourtOverview);
    if (court.isEmpty) {
      return failAndExit(0);
    }

    String? chosenHall;
    for (final hall in courtHalls) {
      if (_resolveLabelMatches(court, hall).length == 1) {
        chosenHall = hall;
        break;
      }
    }
    if (chosenHall == null) {
      final anyHall = court.where((i) {
        final f = foldVietnamese(i.text);
        return f.startsWith('dien ') || f.contains('khai hoang');
      }).firstOrNull;
      if (anyHall == null || !await gameGesture(anyHall.x, anyHall.y)) {
        return failAndExit(0);
      }
      chosenHall = anyHall.text;
    } else if (!await tapRecognizedText(court, chosenHall)) {
      return failAndExit(0);
    }

    bool isAlreadyClaimed(List<GameText> items) =>
        _hasLabels(items, ['Đã lĩnh']) ||
        _hasLabels(items, ['Đã bái']) ||
        _hasLabels(items, ['Đã thỉnh an']) ||
        items.any((i) {
          final f = foldVietnamese(i.text);
          return f == 'da linh' || f == 'da bai' || f == 'da thinh an';
        });

    GameText? findWorshipBtn(List<GameText> items) {
      final btns = items.where((i) {
        final f = foldVietnamese(i.text);
        return f == 'bai' || f == 'thinh an';
      }).toList()
        ..sort((a, b) => b.y.compareTo(a.y));
      return btns.isEmpty ? null : btns.first;
    }

    bool isThroneRoom(List<GameText> items) =>
        !_hasLabels(items, ['Thoát']) &&
        (items.any((i) => containsText(i.text, 'quan pham cua toi')) ||
            items.any((i) => containsText(i.text, 'bong loc')) ||
            isAlreadyClaimed(items) ||
            findWorshipBtn(items) != null);

    var throne = await _waitForScreen(isThroneRoom);
    if (throne.isEmpty) {
      return failAndExit(0);
    }
    final alreadyClaimed = isAlreadyClaimed(throne);
    if (!alreadyClaimed) {
      final worshipBtn = findWorshipBtn(throne);
      if (worshipBtn == null || !await gameGesture(worshipBtn.x, worshipBtn.y)) {
        return failAndExit(0);
      }
      await Future<void>.delayed(const Duration(milliseconds: 550));
      var result = await _waitForScreen(
        (items) =>
            isAlreadyClaimed(items) ||
            items.any((i) {
              final f = foldVietnamese(i.text);
              return f.contains('chuc mung') ||
                  f.contains('nhan duoc') ||
                  f.contains('nhap cho trong');
            }),
        timeout: const Duration(seconds: 6),
      );
      if (result.isNotEmpty && !isAlreadyClaimed(result)) {
        await _dismissGenericReward(result);
        await Future<void>.delayed(const Duration(milliseconds: 450));
        result = await _waitForScreen(isAlreadyClaimed, timeout: const Duration(seconds: 5));
      }
      if (result.isEmpty) {
        return failAndExit(0);
      }
    }

    final attempts = alreadyClaimed ? 0 : 1;
    if (!await tapGameBack()) {
      return failAndExit(attempts);
    }
    final exit = await _waitForScreen(isCourtOverview);
    if (exit.isEmpty || !await tapRecognizedText(exit, 'Thoát')) {
      return failAndExit(attempts);
    }
    final returnToEstate = await _waitForLabels(['Về Phủ', 'Kinh Thành']);
    if (returnToEstate.isEmpty) {
      return failAndExit(attempts);
    }
    if (!stayInCity) {
      if (!await tapRecognizedText(returnToEstate, 'Về Phủ') ||
          (await _waitForScreen(_isEstateHome)).isEmpty) {
        return (outcome: _uncertainOutcome, confirmedAttempts: attempts);
      }
    }
    return (
      outcome: alreadyClaimed ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: attempts,
    );
  }

  Future<TaskExecution> craftFreeEquipment({
    required int limit,
    required Future<bool> Function() tapGameBack,
  }) async {
    if (!await _openCityTask('Binh khố')) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    var screen = await _waitForScreen((items) => _smithFreeTurns(items) != null);
    var remaining = _smithFreeTurns(screen);
    var count = 0;
    while (remaining != null && remaining > 0 && count < limit) {
      final craftBtn = _findSmithCraftOneButton(screen);
      if (craftBtn == null || !await gameGesture(craftBtn.x, craftBtn.y)) break;
      // Wait for smithing hammer animation before polling reward/updated turns so we don't tap mid-animation.
      await Future<void>.delayed(const Duration(milliseconds: 950));
      var dismissed = false;
      for (var dismissTry = 0; dismissTry < 5 && !cancelled; dismissTry++) {
        final reward = await _waitForScreen(
          (items) {
            final cur = _smithFreeTurns(items);
            return (cur != null && cur < remaining!) ||
                items.any(_isSmithReward) ||
                (dismissTry >= 1 &&
                    cur == null &&
                    _hasLabels(items, ['Binh khố']) &&
                    items.isNotEmpty);
          },
          timeout: Duration(seconds: dismissTry == 0 ? 5 : 4),
        );
        final rewardTurns = _smithFreeTurns(reward);
        if (rewardTurns != null && rewardTurns < remaining) {
          screen = reward;
          dismissed = true;
          break;
        }
        final fallbackScreen = reward.isNotEmpty ? reward : await safeScan();
        final fallbackTurns = _smithFreeTurns(fallbackScreen);
        if (fallbackTurns != null && fallbackTurns < remaining) {
          screen = fallbackScreen;
          dismissed = true;
          break;
        }
        if (fallbackScreen.isEmpty) continue;
        // If a previous tap was swallowed by a lingering reward/animation overlay so
        // the free turn counter is still visible and unchanged, re-tap Chế tạo 1 lần!
        if (fallbackTurns != null && fallbackTurns == remaining && dismissTry >= 1) {
          final retryBtn = _findSmithCraftOneButton(fallbackScreen);
          if (retryBtn != null) {
            await gameGesture(retryBtn.x, retryBtn.y);
            await Future<void>.delayed(const Duration(milliseconds: 950));
          }
          continue;
        }
        if (!await _dismissSmithReward(fallbackScreen)) {
          final maxR = fallbackScreen
              .map((e) => e.right)
              .reduce((a, b) => a > b ? a : b);
          final maxY = fallbackScreen
              .map((e) => e.y)
              .reduce((a, b) => a > b ? a : b);
          await gameGesture((maxR * 0.5).clamp(240.0, 540.0), maxY * 0.48);
        }
        await Future<void>.delayed(const Duration(milliseconds: 550));
        final after = await _waitForScreen(
          (items) {
            final cur = _smithFreeTurns(items);
            return cur != null && cur < remaining!;
          },
          timeout: const Duration(seconds: 4),
        );
        final afterTurns = _smithFreeTurns(after);
        if (afterTurns != null && afterTurns < remaining) {
          screen = after;
          dismissed = true;
          break;
        }
      }
      if (!dismissed) break;
      remaining = _smithFreeTurns(screen);
      if (remaining == null) break;
      count++;
      // Let any lingering 'Phế Liệu Chế Tạo' / reward animation finish before tapping again.
      if (remaining > 0 && count < limit) {
        final hasScrapToast = screen.any(
          (i) => foldVietnamese(i.text).contains('phe lieu'),
        );
        await Future<void>.delayed(
          Duration(milliseconds: hasScrapToast ? 1200 : 750),
        );
      }
    }
    if (remaining != 0 && count < limit) {
      // Always try to exit Binh khố back to Kinh Thành cleanly so we never strand recovery inside Binh khố.
      await _returnFromCityTask(tapGameBack);
      return (outcome: _uncertainOutcome, confirmedAttempts: count);
    }
    final returned = await _returnFromCityTask(tapGameBack);
    return (
      outcome: !returned
          ? _uncertainOutcome
          : count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  bool _isSmithReward(GameText item) {
    final text = foldVietnamese(item.text);
    return text.contains('nhan duoc do bao ho') ||
        text.contains('do bao ho co the mac') ||
        text.contains('chi tiet mon khach') ||
        text.contains('hieu luc trong chi tiet');
  }

  Future<bool> _dismissSmithReward(List<GameText> screen) async {
    final headers = screen.where((item) => matchesText(item.text, 'binh khố'));
    final rewards = screen.where(_isSmithReward).toList();
    if (headers.length == 1 && rewards.isNotEmpty) {
      final header = headers.single;
      final reward = rewards.first;
      if (reward.y > header.y) {
        final text = foldVietnamese(reward.text);
        if (text.contains('nhan duoc do bao ho')) {
          final backgroundY = header.y + (reward.y - header.y) * 0.65;
          return gameGesture(reward.x, backgroundY);
        }
        // White description line sits mid-screen; tap clear dark space below it.
        return gameGesture(header.x, reward.y + header.height * 3.5);
      }
    }
    if (headers.length == 1) {
      final header = headers.single;
      final maxRight = screen
          .map((item) => item.right)
          .reduce((a, b) => a > b ? a : b);
      final width = maxRight > header.right ? maxRight : header.x * 2;
      return gameGesture(width * 0.5, header.y + width * 1.55);
    }
    return false;
  }

  GameText? _findSmithCraftOneButton(List<GameText> screen) {
    final exact = screen
        .where((item) => matchesText(item.text, 'chế tạo 1 lần'))
        .toList();
    if (exact.length == 1) return exact.single;
    // Handle real OCR drops on thin font: "Chế tạo 1 ân", "Chë tạo 1 lân", "Chếtạo 1 an".
    final fuzzy = screen.where((item) {
      final t = foldVietnamese(item.text);
      if (t.contains('10') || t.contains('1o')) return false;
      return RegExp(r'^ch[e3]\s*t[ao]o\s*1(?:\s*[li]?[ao]?n)?$').hasMatch(t);
    }).toList();
    return fuzzy.length == 1 ? fuzzy.single : null;
  }

  GameText? _findSmithCraftTenButton(List<GameText> screen) {
    final exact = screen
        .where((item) => matchesText(item.text, 'chế tạo 10 lần'))
        .toList();
    if (exact.length == 1) return exact.single;
    final fuzzy = screen.where((item) {
      final t = foldVietnamese(item.text);
      return RegExp(r'^ch[e3]\s*t[ao]o\s*1[0o](?:\s*[li]?[ao]?n)?$').hasMatch(t);
    }).toList();
    return fuzzy.length == 1 ? fuzzy.single : null;
  }

  int? _smithFreeTurns(List<GameText> screen) {
    if (!_hasLabels(screen, ['Binh khố']) || screen.any(_isSmithReward)) {
      return null;
    }
    final button = _findSmithCraftOneButton(screen);
    if (button == null) return null;
    bool belowButton(GameText item, GameText button) {
      final dy = item.y - button.y;
      final dx = (item.x - button.x).abs();
      final maxDy = (button.height * 6.5).clamp(110.0, 260.0);
      final maxDx = (button.height * 6.5).clamp(140.0, 320.0);
      return dy > 0 && dy <= maxDy && dx <= maxDx;
    }
    final counters = screen.where((item) => belowButton(item, button));
    final free = RegExp(r'^mien\s*phi\s*hom\s*nay\s*:\s*([0-9Oo]+)\s*[/|]\s*[1-9][0-9]*$');
    final material = RegExp(r'^([0-9Oo]+)\s*[/|]\s*1(?:\s*[+t])?$');
    final counts = <int>[];
    for (final item in counters) {
      final text = foldVietnamese(item.text);
      final match = free.firstMatch(text);
      if (match != null) counts.add(_parseOcrInt(match.group(1)!));
      final stockRaw = material.firstMatch(text)?.group(1);
      if (stockRaw == null) continue;
      final stock = '${_parseOcrInt(stockRaw)}';
      final bulkButton = _findSmithCraftTenButton(screen);
      // Both buttons show the same stock when crafting uses materials (no free attempts left).
      final bulkCost =
          RegExp('^${stock.replaceAll('0', '[0Oo]')}\\s*[/|]\\s*1[0Oo](?:\\s*[+t])?\$');
      if (stock == '0' ||
          (bulkButton != null && screen.any((item) =>
              belowButton(item, bulkButton) &&
              bulkCost.hasMatch(foldVietnamese(item.text)))) ||
          !screen.any((item) => foldVietnamese(item.text).contains('mien phi'))) {
        counts.add(0);
      }
    }
    return counts.length == 1 ? counts.single : null;
  }

  Future<TaskExecution> collectExileReward({
    required Future<bool?> Function() hasReadyBadge,
    required Future<bool> Function() tapGameBack,
  }) async {
    if (!await _openCityTask('Lưu đày')) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    const labels = ['Tháp Ninh Cổ', 'Nhận Nhanh'];
    final before = await _waitForLabels(labels);
    if (before.isEmpty) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }

    bool hasExp(List<GameText> screen) => screen.any(
          (item) =>
              normalize(item.text).contains('exp thư tịch') ||
              containsText(item.text, 'exp thu tich'),
        );
    final badge = await hasReadyBadge();
    final exp = hasExp(before);
    // Trust OCR 'EXP Thư Tịch' presence/absence directly; on FHD+ screens the
    // visual red-dot template can return null/stale even when OCR confirms ready state.
    final shouldClaim = exp || badge == true;

    var count = 0;
    if (shouldClaim) {
      if (!await tapRecognizedText(before, 'Nhận Nhanh')) {
        return (outcome: _uncertainOutcome, confirmedAttempts: 0);
      }
      final after = await _waitForScreen(
        (screen) => _hasLabels(screen, labels) && !hasExp(screen),
      );
      if (after.isEmpty) {
        return (outcome: _uncertainOutcome, confirmedAttempts: 0);
      }
      count = 1;
    }

    final returned = await _returnFromCityTask(tapGameBack);
    return (
      outcome: !returned
          ? _uncertainOutcome
          : shouldClaim ? TaskOutcome.completed : TaskOutcome.noFreeAttempts,
      confirmedAttempts: count,
    );
  }

  Future<TaskExecution> inviteLibraryTutor({
    required Future<bool> Function() tapGameBack,
  }) async {
    if (!await _openCityTask('Tàng Kinh Các')) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    Future<bool> exitLibrary() async {
      var returned = await _returnFromCityTask(tapGameBack);
      if (!returned && !cancelled) {
        returned = await _returnFromCityTask(tapGameBack);
      }
      return returned;
    }

    bool isTutorButton(GameText item) {
      final f = foldVietnamese(item.text);
      return f == 'phu dao' || f == 'moi phu dao' || f == 'dong minh phu dao';
    }
    var library = await _waitForScreen(
      (screen) => _hasLabels(screen, ['Tàng Kinh Các']),
      timeout: const Duration(seconds: 5),
    );
    if (library.isEmpty) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    final tutorBtns = library.where(isTutorButton).toList();
    if (tutorBtns.isEmpty) {
      // Tàng Kinh Các opened cleanly, but no "Phụ đạo" button is shown (e.g. finished book
      // waiting to be collected, already invited today, or no alliance).
      final returned = await exitLibrary();
      return (
        outcome: returned ? TaskOutcome.noFreeAttempts : _uncertainOutcome,
        confirmedAttempts: 0,
      );
    }
    if (!await gameGesture(tutorBtns.first.x, tutorBtns.first.y)) {
      await exitLibrary();
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    bool isInvitedToast(GameText item) {
      final f = foldVietnamese(item.text);
      return f.contains('da moi dong minh phu dao') ||
          f.contains('moi thanh cong') ||
          f.contains('phu dao thanh cong');
    }
    bool isNoAttemptToast(GameText item) {
      final f = foldVietnamese(item.text);
      return f.contains('da het so lan') ||
          f.contains('hom nay da') ||
          f.contains('chua gia nhap') ||
          f.contains('khong co lien minh') ||
          f.contains('da moi phu dao');
    }
    final result = await _waitForScreen(
      (screen) =>
          _hasLabels(screen, ['Tàng Kinh Các']) &&
          screen.any((item) => isInvitedToast(item) || isNoAttemptToast(item)),
      timeout: const Duration(seconds: 6),
    );
    if (result.isEmpty) {
      await exitLibrary();
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    final tappedToast = result.firstWhere(
      (item) => isInvitedToast(item) || isNoAttemptToast(item),
    );
    final invited = isInvitedToast(tappedToast);
    // Dismiss the centered floating toast before tapping the top-right back arrow.
    await gameGesture(tappedToast.x, tappedToast.y + 4 * tappedToast.height);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final returned = await exitLibrary();
    if (!returned) {
      return (
        outcome: _uncertainOutcome,
        confirmedAttempts: invited ? 1 : 0,
      );
    }
    return (
      outcome: invited ? TaskOutcome.completed : TaskOutcome.noFreeAttempts,
      confirmedAttempts: invited ? 1 : 0,
    );
  }

  Future<TaskExecution> runPrison({
    required Future<bool> Function() tapGameBack,
    required Future<bool> Function(GameText label) ensureQuickEducation,
    int? maxPrisoners,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (maxPrisoners != null && maxPrisoners <= 0) {
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }
    if (!await _openCityTask('Nhà lao')) return uncertain();

    var screen = await _waitForScreen((items) =>
        _prisonRenown(items) != null || _isPrisonRenownReminder(items));
    Future<TaskExecution> exitUncertain() async {
      await _returnFromCityTask(tapGameBack);
      return uncertain();
    }

    while (!cancelled) {
      if (maxPrisoners != null && count >= maxPrisoners) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (outcome: TaskOutcome.completed, confirmedAttempts: count);
      }
      if (_isPrisonRenownReminder(screen)) {
        final headers = screen.where((item) => matchesText(item.text, 'nhà lao'));
        final reminders = screen.where((item) => matchesText(item.text, 'nhắc nhở'));
        if (headers.length != 1 || reminders.length != 1) return exitUncertain();
        final header = headers.single;
        final reminder = reminders.single;
        if (reminder.y <= header.y ||
            !await gameGesture(reminder.x, (reminder.y + header.y) / 2)) {
          return exitUncertain();
        }
        final dismissed = await _waitForScreen((items) =>
            _prisonRenown(items) != null &&
            !_hasLabels(items, ['Nhắc nhở']) &&
            !_hasLabels(items, ['Đến Ải']));
        if (dismissed.isEmpty || !await _returnFromCityTask(tapGameBack)) {
          return uncertain();
        }
        return (
          outcome: count > 0 ? TaskOutcome.completed : TaskOutcome.noFreeAttempts,
          confirmedAttempts: count,
        );
      }
      final renown = _prisonRenown(screen);
      if (renown == null) return exitUncertain();
      final intro = screen.where((item) =>
          RegExp(r'^pham nhan\s+[0-9]+$').hasMatch(foldVietnamese(item.text)));
      if (intro.isNotEmpty) {
        final headers = screen.where((item) => matchesText(item.text, 'nhà lao'));
        if (intro.length != 1 || headers.length != 1) return exitUncertain();
        final title = intro.single;
        final header = headers.single;
        if (title.y <= header.y ||
            !await gameGesture(title.x, (title.y + header.y) / 2)) {
          return exitUncertain();
        }
        final foldedTitle = foldVietnamese(title.text);
        screen = await _waitForScreen((items) =>
            _prisonRenown(items) == renown &&
            items.every((item) => foldVietnamese(item.text) != foldedTitle));
        if (screen.isEmpty) {
        if (count > 0) {
          // Already educated prisoner(s); remaining renown or prisoner pool may now be exhausted.
          if (await _returnFromCityTask(tapGameBack)) {
            return (outcome: TaskOutcome.completed, confirmedAttempts: count);
          }
        }
        return exitUncertain();
      }
      }
      if (renown == 0) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (
          outcome: count > 0 ? TaskOutcome.completed : TaskOutcome.noFreeAttempts,
          confirmedAttempts: count,
        );
      }
      final quick = screen.where(
        (item) => foldVietnamese(item.text).startsWith('giao duc nhanh'),
      );
      if (quick.length != 1) return exitUncertain();
      // Best-effort enable quick education; if checkbox pixel contrast is borderline on
      // some screens, still proceed to educate the prisoner rather than aborting Nhà lao.
      await ensureQuickEducation(quick.single);
      Iterable<GameText> findPrompts(List<GameText> items) => items.where((item) {
        final f = foldVietnamese(item.text);
        return f.contains('nhap de trung') || f.contains('phat pham nhan');
      });
      Iterable<GameText> findNames(List<GameText> items) => items.where(
        (item) => foldVietnamese(item.text).startsWith('pham nhan:'),
      );
      var prompts = findPrompts(screen);
      var names = findNames(screen);
      // Right after dismissing "Phạm nhân N" intro card, the prisoner nameplate may take
      // ~0.5-1s to fade in while speech bubbles briefly overlap the prompt text.
      if (names.isEmpty && !cancelled) {
        final settledPrisoner = await _waitForScreen(
          (items) =>
              _prisonRenown(items) != null &&
              (findNames(items).isNotEmpty ||
                  items.any((i) => matchesText(i.text, 'tử tù'))),
          timeout: const Duration(milliseconds: 2200),
        );
        if (settledPrisoner.isNotEmpty) {
          screen = settledPrisoner;
          prompts = findPrompts(screen);
          names = findNames(screen);
        }
      }
      if (prompts.isNotEmpty && names.length == 1) {
        final prompt = prompts.first;
        final name = names.single;
        if (name.y <= prompt.y ||
            !await gameGesture(prompt.x, (prompt.y + name.y) / 2)) {
          return exitUncertain();
        }
      } else {
        final inmates = screen.where((item) => matchesText(item.text, 'tử tù'));
        final headers = screen.where((item) => matchesText(item.text, 'nhà lao'));
        final hpLabels = screen.where(
          (item) => RegExp(r'^hp\s*:\s*[1-9][0-9]*%$').hasMatch(foldVietnamese(item.text)),
        );
        if (inmates.length == 1 && headers.length == 1) {
          final inmate = inmates.single;
          final height = inmate.y - headers.single.y;
          if (height <= 0 || !await gameGesture(inmate.x, inmate.y - height * 0.2)) {
            return exitUncertain();
          }
        } else if (names.length == 1 && headers.length == 1) {
          // Fallback: tap prisoner body right above "Phạm nhân: <name>" even if speech bubble OCR missed.
          final name = names.single;
          final height = name.y - headers.single.y;
          if (height <= 0 || !await gameGesture(name.x, name.y - height * 0.22)) {
            return exitUncertain();
          }
        } else if (hpLabels.length == 1 && headers.length == 1) {
          // Fallback: when nameplate OCR is missed while prisoner HP > 0% is visible, tap prisoner body.
          final hp = hpLabels.single;
          final height = hp.y - headers.single.y;
          if (height <= 0 || !await gameGesture(hp.x, headers.single.y + height * 0.58)) {
            return exitUncertain();
          }
        } else {
          return exitUncertain();
        }
      }
      screen = await _waitForScreen((items) {
        if (items.any((i) =>
            containsText(i.text, 'giao duc ket thuc') ||
            foldVietnamese(i.text) == 'hp: 0%')) {
          return false;
        }
        final updated = _prisonRenown(items);
        return _isPrisonRenownReminder(items) ||
            (updated != null && updated < renown);
      });
      if (screen.isEmpty) {
        if (count > 0) {
          // Already educated prisoner(s); remaining renown or prisoner pool may now be exhausted.
          if (await _returnFromCityTask(tapGameBack)) {
            return (outcome: TaskOutcome.completed, confirmedAttempts: count);
          }
        }
        return exitUncertain();
      }
      final updated = _prisonRenown(screen);
      if (updated != null && updated < renown) count++;
      if (maxPrisoners != null && count >= maxPrisoners) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (outcome: TaskOutcome.completed, confirmedAttempts: count);
      }
    }
    return exitUncertain();
  }

  bool _isPrisonRenownReminder(List<GameText> screen) =>
      (_hasLabels(screen, ['Nhà lao', 'Đến Ải']) ||
          _hasLabels(screen, ['Nhắc nhở', 'Đến Ải'])) &&
      screen.any((item) {
        final f = foldVietnamese(item.text);
        return f.contains('danh vong') ||
            f.contains('chien thang ai') ||
            f.contains('khong du');
      });

  int? _prisonRenown(List<GameText> screen) {
    if (!_hasLabels(screen, ['Nhà lao']) ||
        !screen.any((i) => foldVietnamese(i.text).startsWith('giao duc nhanh'))) {
      return null;
    }
    final pattern = RegExp(r'danh vong hien tai\s*:\s*([0-9Oo]+)\s*[/|]\s*([0-9Oo]+)');
    final rows = screen
        .map((item) => pattern.firstMatch(foldVietnamese(item.text)))
        .whereType<RegExpMatch>();
    if (rows.length != 1) return null;
    final current = _parseOcrInt(rows.single.group(1)!);
    final maximum = _parseOcrInt(rows.single.group(2)!);
    return maximum > 0 && current <= maximum ? current : null;
  }

  Future<TaskExecution> runEstate({
    required Future<bool> Function() tapGameBack,
    required Future<void> Function(String activity, int count) recordActivity,
    Future<bool> Function()? recoverToEstate,
  }) async {
    final activities = <String, Future<TaskExecution> Function()>{
      'Chính vụ': () => runGovernmentAffairs(
        openGovernmentAffairs: _openGovernmentAffairs,
        tapGameBack: tapGameBack,
      ),
      'Hoa An': () => runEstateBusiness(
        openEstateBusiness: () => _openEstateActivity(['Hoa An']),
        tapGameBack: tapGameBack,
      ),
      'Tri Kỷ': () => runConfidants(
        openConfidants: () => _openEstateActivity(['Tri Kỷ']),
        tapGameBack: tapGameBack,
      ),
      'Hài Nhi': () => _runChildren(tapGameBack),
    };
    var count = 0;
    var hadUncertainty = false;
    for (final activity in activities.entries) {
      if (cancelled) break;
      final pre = await safeScan();
      if (_hasLabels(pre, ['Về Phủ']) && !_isEstateHome(pre)) {
        await tapRecognizedText(pre, 'Về Phủ');
        await _waitForScreen(_isEstateHome, timeout: const Duration(seconds: 4));
      }
      final result = await activity.value();
      if (result.confirmedAttempts > 0) {
        count += result.confirmedAttempts;
        await recordActivity(activity.key, result.confirmedAttempts);
      }
      if (result.outcome != TaskOutcome.completed &&
          result.outcome != TaskOutcome.noFreeAttempts) {
        if (cancelled || recoverToEstate == null) {
          return (outcome: result.outcome, confirmedAttempts: count);
        }
        hadUncertainty = true;
        if (!await recoverToEstate()) {
          return (outcome: result.outcome, confirmedAttempts: count);
        }
      }
    }
    return (
      outcome: cancelled
          ? TaskOutcome.interrupted
          : (count > 0
              ? TaskOutcome.completed
              : (hadUncertainty
                  ? _uncertainOutcome
                  : TaskOutcome.noFreeAttempts)),
      confirmedAttempts: count,
    );
  }

  Future<bool> _tapEstateCandidates(List<({double x, double y})> candidates) async {
    for (var i = 0; i < candidates.length && !cancelled; i++) {
      final pt = candidates[i];
      if (!await gameGesture(pt.x, pt.y)) continue;
      if (i == candidates.length - 1) return true;
      final leftEstate = await _waitForScreen(
        (items) => items.isNotEmpty && !_isEstateHome(items),
        timeout: const Duration(milliseconds: 2600),
      );
      if (leftEstate.isNotEmpty) return true;
    }
    return false;
  }

  Future<bool> _openGovernmentAffairs() async {
    final screen = await _waitForScreen(_isEstateHome);
    if (screen.isEmpty) return false;
    final candidates = <({double x, double y})>[];
    final exit = _resolveLabelMatches(screen, 'Xuất Phủ').firstOrNull?.item;
    final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final width = exit != null && exit.right > 0
        ? exit.right * 1.02
        : (maxR > 480 ? maxR : 720.0);
    final footerItems = screen.where((item) =>
        containsText(item.text, 'phu trach') ||
        containsText(item.text, 'kinh thanh') ||
        containsText(item.text, 'cua tiem')).toList();
    final footerY = footerItems.isNotEmpty
        ? footerItems.map((item) => item.y).reduce((a, b) => a > b ? a : b)
        : 0.0;

    // 1. Speech bubble above the real Sư Gia NPC is the most reliable cue.
    final bubble = screen
        .where((item) =>
            (containsText(item.text, 'chính vụ') ||
                containsText(item.text, 'phê duyệt')) &&
            !containsText(item.text, 'xử lý chính vụ') &&
            !item.text.contains('('))
        .firstOrNull;
    if (bubble != null) {
      candidates.add((x: bubble.x, y: bubble.y + 3 * bubble.height));
    }

    // 2. Direct "Sư Gia" nameplate — strictly exclude the left-rail "Tiểu Sư Gia" icon
    // whose 2nd line OCRs as "Sư Gia" right above Hòm Thư / Đạo Cụ.
    final homThu = screen.where((i) {
      final f = foldVietnamese(i.text);
      return f == 'hom thu' || f == 'homthu' || f.startsWith('hom th');
    }).firstOrNull;
    final tieuLabels = screen.where((i) {
      final f = foldVietnamese(i.text);
      return f.contains('tieu') || f == 'teu' || f.startsWith('teu ');
    }).toList();
    final direct = screen.where((item) {
      if (!matchesText(item.text, 'sư gia')) return false;
      final isNearTieu = tieuLabels.any(
        (t) => (t.x - item.x).abs() <= 95 && item.y >= t.y - 10 && item.y <= t.y + 95,
      );
      if (isNearTieu) return false;
      if (homThu != null &&
          (homThu.x - item.x).abs() <= 75 &&
          homThu.y > item.y &&
          homThu.y - item.y <= width * 0.25) {
        return false;
      }
      if (footerY > 0 && item.x < width * 0.13 && item.y > footerY - width * 0.80) {
        return false;
      }
      return true;
    }).toList();
    if (direct.length == 1) {
      candidates.add((x: direct.single.x, y: direct.single.y));
    }

    final tsg = screen
        .where((item) => matchesText(item.text, 'tiểu sư gia'))
        .firstOrNull;
    if (tsg != null) {
      final tapX = (tsg.x + width * 0.065).clamp(width * 0.10, width * 0.26);
      final tapY = (tsg.y - width * 0.155).clamp(width * 0.40, tsg.y - 40.0);
      candidates.add((x: tapX, y: tapY));
    }
    // Verified Sư gia body center on Phủ Trạch (left standing NPC).
    if (footerItems.isNotEmpty) {
      final minY = exit != null ? exit.y + exit.height : width * 0.30;
      if (footerY > minY) {
        final tapY = (footerY - width * 0.85).clamp(minY, footerY - width * 0.15);
        candidates.add((x: width * 0.14, y: tapY));
      }
    }
    return _tapEstateCandidates(candidates);
  }

  Future<bool> _openEstateActivity(List<String> labels) async {
    final screen = await _waitForScreen(_isEstateHome);
    if (screen.isEmpty) return false;
    final folded = labels.map(foldVietnamese).toSet();
    final candidates = <({double x, double y})>[];

    final directBubbleNeedles = <String>[
      if (folded.contains('tri ky')) ...['gio lon', 'vao phong'],
      if (folded.contains('hai nhi')) 'phu than',
    ];
    for (final needle in directBubbleNeedles) {
      final bubble = screen
          .where((item) => containsText(item.text, needle))
          .firstOrNull;
      if (bubble != null) {
        candidates.add((x: bubble.x, y: bubble.y));
        break;
      }
    }

    for (final label in labels) {
      final matches = _resolveLabelMatches(screen, label);
      if (matches.length == 1) {
        final match = matches.single;
        // Tri Kỷ's label sits on Hoa An's overlapping sprite; aim higher at Tri Kỷ.
        final tapY = folded.contains('tri ky')
            ? match.tapY - (match.item.height * 4.5).clamp(90.0, 210.0)
            : match.tapY;
        candidates.add((x: match.tapX, y: tapY));
        break;
      }
    }

    if (folded.contains('hoa an')) {
      // Real brush-font OCR often reads Hoa An as "HoaAn", "HoaA", "HoaAu", "Hoa fu" around (35%W, 60%H).
      final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      final wEst = maxR > 480 ? maxR : 720.0;
      final hEst = maxY > 900 ? maxY * 1.04 : 1600.0;
      final hoaAnFuzzy = screen.where((item) {
        final t = foldVietnamese(item.text);
        return item.x >= wEst * 0.24 &&
            item.x <= wEst * 0.52 &&
            item.y >= hEst * 0.45 &&
            item.y <= hEst * 0.72 &&
            (t == 'hoa an' ||
                t == 'hoaan' ||
                t == 'hoaa' ||
                t == 'hoa a' ||
                t == 'hoaau' ||
                t == 'hoa au' ||
                t == 'hoa fu');
      }).firstOrNull;
      if (hoaAnFuzzy != null) {
        candidates.add((x: hoaAnFuzzy.x, y: hoaAnFuzzy.y));
      }
      for (final needle in const ['tu san', 'cho xu ly']) {
        final bubble = screen
            .where((item) => containsText(item.text, needle))
            .firstOrNull;
        if (bubble != null) {
          candidates.add((x: bubble.x, y: bubble.y + 3.2 * bubble.height));
          break;
        }
      }
    }

    // Verified NPC body centers on Phủ Trạch (if brush label/bubble tap sits off the hitbox).
    final exit = _resolveLabelMatches(screen, 'Xuất Phủ').firstOrNull?.item;
    final footerItems = screen.where((item) =>
        containsText(item.text, 'phu trach') ||
        containsText(item.text, 'kinh thanh') ||
        containsText(item.text, 'cua tiem')).toList();
    if (footerItems.isNotEmpty) {
      final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final width = exit != null && exit.right > 0
          ? exit.right * 1.02
          : (maxR > 480 ? maxR : 720.0);
      final minY = exit != null ? exit.y + exit.height : width * 0.30;
      final footerY = footerItems
          .map((item) => item.y)
          .reduce((a, b) => a > b ? a : b);
      double yUpFromFooter(double ratio) =>
          (footerY - width * ratio).clamp(minY, footerY - width * 0.15);
      if (footerY > minY) {
        if (folded.contains('hoa an')) {
          // Real Hoa An nameplate sits at ~(35%W, 60%H); keep old 47%W as backup.
          candidates.add((x: width * 0.35, y: yUpFromFooter(0.84)));
          candidates.add((x: width * 0.47, y: yUpFromFooter(0.72)));
        }
        if (folded.contains('tri ky')) {
          candidates.add((x: width * 0.76, y: yUpFromFooter(0.79)));
        }
        if (folded.contains('hai nhi')) {
          candidates.add((x: width * 0.90, y: yUpFromFooter(0.60)));
        }
      }
    }
    return _tapEstateCandidates(candidates);
  }

  Future<TaskExecution> _runChildren(Future<bool> Function() tapGameBack) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    Future<TaskExecution> backOutUncertain() async {
      await tapGameBack();
      await _waitForScreen(_isEstateHome, timeout: const Duration(seconds: 4));
      return uncertain();
    }
    if (!await _openEstateActivity(['Hài Nhi'])) return uncertain();

    bool isChildrenScreen(List<GameText> items) =>
        _hasLabels(items, ['Hài nhi của tôi']) ||
        items.any((i) => containsText(i.text, 'chua co hai nhi'));

    bool isChildrenNonActionable(List<GameText> items) {
      if (!isChildrenScreen(items)) return false;
      if (_childrenQuickButton(items)?.exhausted == false) return false;
      final hasSingleNurture = _findSingleNurtureBtn(items) != null;
      if (hasSingleNurture) return false;
      return items.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('chua co hai nhi') ||
            f.contains('khoa cu') ||
            f.contains('dat ten') ||
            f == 'hoi phuc' ||
            f.startsWith('hoi phuc ');
      });
    }

    var screen = await _waitForScreen(
      (items) =>
          _childrenQuickButton(items) != null ||
          _findSingleNurtureBtn(items) != null ||
          isChildrenNonActionable(items),
    );
    if (screen.isEmpty) return backOutUncertain();

    final button = _childrenQuickButton(screen);
    if (button != null) {
      if (!button.exhausted) {
        if (!await gameGesture(button.x, button.y)) return backOutUncertain();
        await Future<void>.delayed(const Duration(milliseconds: 550));
        var after = await _waitForScreen(
          (items) =>
              _childrenQuickButton(items)?.exhausted == true ||
              isChildrenNonActionable(items) ||
              items.any((i) {
                final f = foldVietnamese(i.text);
                return f.contains('chuc mung') ||
                    f.contains('nhan duoc') ||
                    f.contains('nhap cho trong');
              }),
          timeout: const Duration(seconds: 6),
        );
        if (after.isNotEmpty &&
            _childrenQuickButton(after)?.exhausted != true &&
            !isChildrenNonActionable(after)) {
          await _dismissGenericReward(after);
          await Future<void>.delayed(const Duration(milliseconds: 450));
          after = await _waitForScreen(
            (items) =>
                _childrenQuickButton(items)?.exhausted == true ||
                isChildrenNonActionable(items),
            timeout: const Duration(seconds: 5),
          );
        }
        if (after.isEmpty) return backOutUncertain();
        count = 1;
      }
    } else if (!isChildrenNonActionable(screen)) {
      // VIP0 fallback: tap single "Nuôi" button up to 6 times safely.
      for (var step = 0; step < 6 && !cancelled; step++) {
        if (await _cancelSpendDialogIfPresent(screen)) break;
        if (await _dismissGenericReward(screen)) {
          await Future<void>.delayed(const Duration(milliseconds: 450));
          screen = await safeScan();
          continue;
        }
        final single = _findSingleNurtureBtn(screen);
        if (single == null) break;
        if (!await gameGesture(single.x, single.y)) return backOutUncertain();
        await Future<void>.delayed(const Duration(milliseconds: 550));
        var after = await safeScan();
        if (await _cancelSpendDialogIfPresent(after)) break;
        if (await _dismissGenericReward(after)) {
          await Future<void>.delayed(const Duration(milliseconds: 450));
          after = await safeScan();
        }
        count++;
        screen = after;
        if (isChildrenNonActionable(screen)) break;
      }
    }

    if (!await tapGameBack() ||
        (await _waitForScreen(_isEstateHome)).isEmpty) {
      return uncertain();
    }
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  GameText? _findSingleNurtureBtn(List<GameText> screen) {
    if (!_hasLabels(screen, ['Hài nhi của tôi'])) return null;
    final maxY = screen.isEmpty
        ? 1600.0
        : screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;
    final btns = screen.where((item) {
      if (item.y < screenH * 0.50) return false;
      final label = foldVietnamese(item.text);
      if (!RegExp(r'^nu[o0][ij]$').hasMatch(label)) return false;
      // Exclude top line of two-line "Nuôi / nhanh".
      final hasNhanhBelow = screen.any((next) =>
          foldVietnamese(next.text) == 'nhanh' &&
          next.y > item.y &&
          next.y - item.y <= 2.5 * item.height &&
          (next.x - item.x).abs() <= 2.5 * item.height);
      return !hasNhanhBelow;
    }).toList()
      ..sort((a, b) => b.y.compareTo(a.y));
    return btns.isEmpty ? null : btns.first;
  }

  ({double x, double y, bool exhausted})? _childrenQuickButton(
    List<GameText> screen,
  ) {
    if (!_hasLabels(screen, ['Hài nhi của tôi'])) return null;
    final maxY = screen.isEmpty
        ? 1600.0
        : screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;
    final lists = screen.where(
      (item) => foldVietnamese(item.text).startsWith('cho hien tai'),
    );
    final list = lists.length == 1 ? lists.single : null;
    final candidates = <({double x, double y, bool exhausted})>[];
    for (final item in screen) {
      if (list != null && item.y <= list.y) continue;
      if (list == null && item.y < screenH * 0.50) continue;
      final label = foldVietnamese(item.text);
      if (RegExp(r'^nu[o0][ij]\s*nhanh$').hasMatch(label) ||
          RegExp(r'^h[o0][ij]\s*phuc\s*nhanh$').hasMatch(label)) {
        candidates.add((
          x: item.x,
          y: item.y,
          exhausted: label.startsWith('h'),
        ));
      } else if (RegExp(r'^nu[o0][ij]$').hasMatch(label) ||
          RegExp(r'^h[o0][ij]\s*phuc\b').hasMatch(label)) {
        final suffix = screen.where((next) =>
            foldVietnamese(next.text) == 'nhanh' &&
            next.y > item.y &&
            next.y - item.y <= 2.5 * item.height &&
            (next.x - item.x).abs() <= 2.5 * item.height);
        if (suffix.length == 1) {
          candidates.add((
            x: item.x,
            y: (item.y + suffix.single.y) / 2,
            exhausted: label.startsWith('h'),
          ));
        }
      }
    }
    return candidates.length == 1 ? candidates.single : null;
  }

  Future<TaskExecution> runGovernmentAffairs({
    required Future<bool> Function() openGovernmentAffairs,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (cancelled || !await openGovernmentAffairs()) return uncertain();

    GameText? readyChoice(List<GameText> items, ({int remaining, GameText? counter}) turns) {
      final counter = turns.counter;
      if (counter == null) return null;
      final reward = RegExp(r'^chinh\s*ti(?:ch|ck|eh|h)\s*\+\s*[1-9][0-9]*$');
      final choices = items
          .where((item) =>
              item.y > counter.y && reward.hasMatch(foldVietnamese(item.text)))
          .toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      // Floating "Chính tích +16" reward toasts drift upward above the real scroll button;
      // always pick the bottom-most match inside the choice parchment.
      if (choices.isNotEmpty) return choices.last;
      // Fallback when ML Kit misses the bottom "Chính Tích +N" label on option 2
      // (e.g. cluttered screen with 20+ items), while option 2 itself is clearly visible.
      final opt2 = items
          .where((item) =>
              item.y > counter.y &&
              RegExp(r'^2\s*[\.\)]').hasMatch(foldVietnamese(item.text)))
          .toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      if (opt2.isNotEmpty) {
        final anchor = opt2.last;
        final tapY = anchor.y + (anchor.height * 2.2).clamp(48.0, 96.0);
        return GameText.fromMap({
          'text': 'Chính Tích',
          'left': counter.x - 80,
          'right': counter.x + 80,
          'top': tapY - anchor.height / 2,
          'bottom': tapY + anchor.height / 2,
        });
      }
      return null;
    }

    bool isReady(List<GameText> items, {int? maxRemaining}) {
      final t = _governmentTurns(items);
      if (t == null) return false;
      if (maxRemaining != null && t.remaining > maxRemaining) return false;
      return t.remaining == 0 || readyChoice(items, t) != null;
    }

    var screen = await _waitForScreen(isReady);
    while (!cancelled) {
      final turns = _governmentTurns(screen);
      if (turns == null) return uncertain();
      if (turns.remaining == 0) {
        if (!await tapGameBack() ||
            (await _waitForScreen(_isEstateHome)).isEmpty) {
          return uncertain();
        }
        return (
          outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
          confirmedAttempts: count,
        );
      }
      final choice = readyChoice(screen, turns);
      if (choice == null || !await gameGesture(choice.x, choice.y)) {
        return uncertain();
      }
      var next = await _waitForScreen(
        (items) => isReady(items, maxRemaining: turns.remaining - 1),
        timeout: const Duration(seconds: 4),
      );
      if (next.isEmpty && !cancelled) {
        // Animation occasionally swallows one tap; re-tap the same choice once cleanly.
        await gameGesture(choice.x, choice.y);
        next = await _waitForScreen(
          (items) => isReady(items, maxRemaining: turns.remaining - 1),
          timeout: const Duration(seconds: 5),
        );
      }
      if (next.isEmpty) return uncertain();
      screen = next;
      count++;
    }
    return uncertain();
  }

  ({int remaining, GameText? counter})? _governmentTurns(List<GameText> screen) {
    if (!_hasLabels(screen, ['Xử lý chính vụ'])) return null;
    if (_hasLabels(screen, ['Chưa có chính vụ cần xử lý']) ||
        screen.any((item) {
          final text = foldVietnamese(item.text);
          return text.contains('chua co chinh vu') ||
              text.contains('cach chinh vu lan sau');
        })) {
      return (remaining: 0, counter: null);
    }
    final pattern =
        RegExp(r'^su kien chinh vu\s*:?\s*([0-9Oo]+)\s*[/|]\s*([0-9Oo]+)$');
    final counters = screen.where((item) => pattern.hasMatch(foldVietnamese(item.text)));
    if (counters.length != 1) return null;
    final counter = counters.single;
    final match = pattern.firstMatch(foldVietnamese(counter.text))!;
    final current = _parseOcrInt(match.group(1)!);
    final maximum = _parseOcrInt(match.group(2)!);
    return maximum > 0 && current <= maximum
        ? (remaining: current, counter: counter)
        : null;
  }

  Future<TaskExecution> runEstateBusiness({
    required Future<bool> Function() openEstateBusiness,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (cancelled || !await openEstateBusiness()) return uncertain();

    List<GameText> businessBtns(List<GameText> screen) => screen
        .where((item) => foldVietnamese(item.text) == 'kinh doanh')
        .toList()
      ..sort((a, b) => a.y.compareTo(b.y));
    bool isRecoverBtn(GameText item) =>
        RegExp(r'^h[o0][ijlt]\s*ph[uv][cs]\.?$').hasMatch(foldVietnamese(item.text));
    bool hasCooldownTimer(GameText item) =>
        RegExp(r'[0-9]{2}:[0-9]{2}:[0-9]{2}').hasMatch(foldVietnamese(item.text));
    bool exhausted(List<GameText> screen) =>
        _hasLabels(screen, ['Kinh doanh tư sản']) &&
        businessBtns(screen).isEmpty &&
        (screen.where(isRecoverBtn).isNotEmpty ||
            screen.where(hasCooldownTimer).isNotEmpty);

    var screen = await _waitForScreen((items) =>
        _hasLabels(items, ['Kinh doanh tư sản']) &&
        (exhausted(items) ||
            _estateQuickCollection(items) != null ||
            businessBtns(items).isNotEmpty));
    if (screen.isEmpty) return uncertain();

    if (!exhausted(screen)) {
      final quick = _estateQuickCollection(screen);
      if (quick != null) {
        if (!await gameGesture(quick.x, quick.y)) return uncertain();
        final done = await _waitForScreen(
          exhausted,
          timeout: const Duration(seconds: 6),
        );
        if (done.isNotEmpty) {
          count = 1;
          screen = done;
        } else {
          screen = await _waitForScreen(
            (items) => _hasLabels(items, ['Kinh doanh tư sản']),
            timeout: const Duration(seconds: 4),
          );
        }
      }
      // Fallback: tap each individual "Kinh doanh" button directly (works on VIP0 / when quick collect is absent or OCR-split).
      for (var tap = 0; tap < 15 && !cancelled && !exhausted(screen); tap++) {
        final btns = businessBtns(screen);
        if (btns.isEmpty) break;
        final btn = btns.first;
        if (!await gameGesture(btn.x, btn.y)) return uncertain();
        count++;
        await Future<void>.delayed(const Duration(milliseconds: 350));
        screen = await _waitForScreen(
          (items) => _hasLabels(items, ['Kinh doanh tư sản']),
          timeout: const Duration(seconds: 4),
        );
        if (screen.isEmpty) return uncertain();
      }
      if (!exhausted(screen) && count == 0) return uncertain();
    }
    if (!await tapGameBack() ||
        (await _waitForScreen(_isEstateHome)).isEmpty) {
      return uncertain();
    }
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  ({double x, double y})? _estateQuickCollection(List<GameText> screen) {
    final business = screen.where((item) => foldVietnamese(item.text) == 'kinh doanh');
    if (business.isEmpty) return null;
    bool belowBusiness(GameText item) =>
        business.every((button) => item.y > button.y && item.x < button.x);
    final quickFull = RegExp(r'^trung\s*t[hn]*[uv]\s*nhanh$');
    final full = screen.where((item) =>
        belowBusiness(item) && quickFull.hasMatch(foldVietnamese(item.text)));
    if (full.length == 1) return (x: full.single.x, y: full.single.y);
    final quickTop = RegExp(r'^trung\s*t[hn]*[uv]$');
    final tops = screen.where((item) =>
        belowBusiness(item) && quickTop.hasMatch(foldVietnamese(item.text)));
    if (tops.length != 1) return null;
    final top = tops.single;
    final bottoms = screen.where((item) =>
        foldVietnamese(item.text) == 'nhanh' &&
        item.y > top.y &&
        item.y - top.y <= 3.2 * top.height &&
        (item.x - top.x).abs() <= 2.5 * top.height);
    if (bottoms.length != 1) return null;
    return (x: top.x, y: (top.y + bottoms.single.y) / 2);
  }

  Future<TaskExecution> runConfidants({
    required Future<bool> Function() openConfidants,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (cancelled || !await openConfidants()) return uncertain();

    bool isIndividualConfidant(List<GameText> items) =>
        _confidantEnergy(items) == null &&
        (items.any((i) => containsText(i.text, 'diem than mat')) ||
            items.any((i) => containsText(i.text, 'diem mi luc')) ||
            (_hasLabels(items, ['Ban thưởng']) && _hasLabels(items, ['Thăm hỏi'])));

    var screen = await _waitForScreen(
      (items) => _confidantEnergy(items) != null || isIndividualConfidant(items),
    );
    if (isIndividualConfidant(screen)) {
      await tapGameBack();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      screen = await _waitForScreen((items) => _confidantEnergy(items) != null);
    }
    while (!cancelled) {
      final energy = _confidantEnergy(screen);
      if (energy == null) return uncertain();
      if (energy == 0) {
        if (!await tapGameBack() ||
            (await _waitForScreen(_isEstateHome)).isEmpty) {
          return uncertain();
        }
        return (
          outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
          confirmedAttempts: count,
        );
      }

      var button = _confidantQuickButton(screen);
      if (button == null) {
        final toggles = screen.where(
          (item) => foldVietnamese(item.text).startsWith('truyen goi nhanh'),
        );
        if (toggles.length == 1 &&
            screen.any((item) =>
                RegExp(r'ngau nhien[^a-z0-9]*$').hasMatch(foldVietnamese(item.text)))) {
          final toggle = toggles.single;
          if (!await gameGesture(toggle.right + 1.2 * toggle.height, toggle.y)) {
            return uncertain();
          }
          screen = await _waitForScreen((items) =>
              _confidantEnergy(items) == energy &&
              _confidantQuickButton(items) != null);
          button = _confidantQuickButton(screen);
        } else {
          // VIP0 fallback: tap "Truyền gọi ngẫu nhiên" directly when quick-call toggle is unavailable.
          final randomFull = screen.where((item) {
            final f = foldVietnamese(item.text);
            return f.contains('truyen goi ngau nhien') ||
                RegExp(r'^ngau nhien[^a-z0-9]*$').hasMatch(f);
          }).toList()
            ..sort((a, b) => b.y.compareTo(a.y));
          if (randomFull.isNotEmpty) {
            button = (x: randomFull.first.x, y: randomFull.first.y);
          }
        }
      }
      if (button == null || !await gameGesture(button.x, button.y)) {
        return uncertain();
      }

      bool confirmedUse(List<GameText> items) {
        final remaining = _confidantEnergy(items);
        return remaining != null && remaining < energy;
      }
      bool confirmation(List<GameText> items) =>
          _hasLabels(items, ['Xác nhận', 'Hủy']) &&
          items.any((item) => foldVietnamese(item.text).contains(
              'truyen goi nhanh se khong sinh con'));
      bool reward(List<GameText> items) =>
          !isIndividualConfidant(items) &&
          (items.any((item) => containsText(item.text, 'exp tri ky')) ||
              (items.any((item) => containsText(item.text, 'chuc mung nhan duoc')) &&
                  items.any((item) => containsText(item.text, 'tri ky'))));
      screen = await _waitForScreen((items) =>
          confirmation(items) ||
          reward(items) ||
          confirmedUse(items) ||
          isIndividualConfidant(items));
      if (isIndividualConfidant(screen)) {
        await tapGameBack();
        await Future<void>.delayed(const Duration(milliseconds: 550));
        screen = await _waitForScreen((items) => _confidantEnergy(items) != null);
        continue;
      }
      if (confirmation(screen)) {
        if (!await tapRecognizedText(screen, 'Xác nhận')) return uncertain();
        screen = await _waitForScreen((items) => reward(items) || confirmedUse(items));
      }
      for (var dismiss = 0; dismiss < 2 && reward(screen) && !cancelled; dismiss++) {
        // The reward screen has a blank area below the reward cards.
        if (!await gameGesture(button.x, button.y * 0.92)) return uncertain();
        screen = await _waitForScreen(
          (items) => confirmedUse(items) || reward(items),
          timeout: const Duration(seconds: 6),
        );
      }
      if (!confirmedUse(screen)) return uncertain();
      count += energy - _confidantEnergy(screen)!;
    }
    return uncertain();
  }

  ({double x, double y})? _confidantQuickButton(List<GameText> screen) {
    final labels = screen
        .where((item) => foldVietnamese(item.text).startsWith('truyen goi nhanh'))
        .toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    final toggle = labels.isEmpty ? null : labels.first;
    final anchors = screen.where(
      (anchor) => containsText(anchor.text, 'tinh luc'),
    ).toList();
    bool isRightButton(GameText item) {
      if (toggle != null) {
        return item.x - toggle.x > 4 * toggle.height &&
            (item.y - toggle.y).abs() < 4 * toggle.height;
      }
      if (anchors.length != 1) return false;
      final anchor = anchors.single;
      return item.x > anchor.right && (item.y - anchor.y).abs() <= 6 * anchor.height;
    }
    if (labels.length >= 2 &&
        foldVietnamese(labels.last.text) == 'truyen goi nhanh' &&
        isRightButton(labels.last)) {
      return (x: labels.last.x, y: labels.last.y);
    }
    final tops = screen.where((item) =>
        foldVietnamese(item.text) == 'truyen goi' && isRightButton(item));
    if (tops.length == 1) {
      final top = tops.single;
      final bottoms = screen.where((item) =>
          foldVietnamese(item.text) == 'nhanh' &&
          item.y > top.y &&
          item.y - top.y <= 2.5 * top.height &&
          (item.x - top.x).abs() <= 2.5 * top.height);
      if (bottoms.length == 1) {
        return (x: top.x, y: (top.y + bottoms.single.y) / 2);
      }
    }
    // Geometric fallback when bold calligraphy on the bottom-right button skips OCR.
    if (anchors.length == 1 &&
        !screen.any((item) => containsText(item.text, 'ngau nhien')) &&
        !screen.any((item) => containsText(item.text, 'hoi phuc'))) {
      final anchor = anchors.single;
      final maxRight = screen
          .map((item) => item.right)
          .reduce((a, b) => a > b ? a : b);
      final estWidth = maxRight > anchor.right * 2 ? maxRight * 1.04 : 720.0;
      if (estWidth > anchor.right * 2.2) {
        return (x: estWidth * 0.88, y: anchor.y + anchor.height * 1.2);
      }
    }
    return null;
  }

  int? _confidantEnergy(List<GameText> screen) {
    const headerCues = [
      'da ket giao',
      'chua ket giao',
      'tinh cam',
      'tri ky hien tai',
      'tri ky het duyen',
    ];
    final matches = headerCues
        .where((cue) => screen.any((item) => containsText(item.text, cue)))
        .length;
    if (matches < 2) {
      return null;
    }
    final inlineTimer = RegExp(r'tinh luc\s*:\s*[0-9Oo]{1,2}\s*:\s*[0-9Oo]{2}\s*:\s*[0-9Oo]{2}');
    final standaloneTimer = RegExp(r'\b[0-9Oo]{1,2}\s*:\s*[0-9Oo]{2}\s*:\s*[0-9Oo]{2}\b');
    final zeroRatio = RegExp(r'\b[0Oo]\s*[/|\\]\s*[1-9][0-9Oo]*\b');
    final refill = screen.any((item) => containsText(item.text, 'hoi phuc'));
    if (refill) {
      final hasTimerOrZero = screen.any((item) {
        final f = foldVietnamese(item.text);
        return inlineTimer.hasMatch(f) ||
            standaloneTimer.hasMatch(f) ||
            zeroRatio.hasMatch(f);
      });
      return hasTimerOrZero ? 0 : null;
    }
    final ratio = RegExp(r'tinh luc\s*:?\s*([0-9Oo]+)\s*[/|\\]\s*([0-9Oo]+)');
    final ratioMatches = screen
        .map((item) => ratio.firstMatch(foldVietnamese(item.text)))
        .whereType<RegExpMatch>();
    if (ratioMatches.length == 1) {
      final current = _parseOcrInt(ratioMatches.single.group(1)!);
      final maximum = _parseOcrInt(ratioMatches.single.group(2)!);
      return maximum > 0 && current <= maximum ? current : null;
    }
    // Support split OCR: "Tinh lực:" label paired with nearby "X/Y" token.
    final energyLabels = screen.where((item) => containsText(item.text, 'tinh luc'));
    final splitRatio = RegExp(r'^([0-9Oo]+)\s*[/|\\]\s*([0-9Oo]+)$');
    for (final anchor in energyLabels) {
      final nearby = screen.where((item) {
        if (item == anchor) return false;
        if ((item.y - anchor.y).abs() > 2.5 * anchor.height) return false;
        if (item.x < anchor.left) return false;
        return splitRatio.hasMatch(foldVietnamese(item.text));
      }).toList();
      if (nearby.length == 1) {
        final m = splitRatio.firstMatch(foldVietnamese(nearby.single.text))!;
        final current = _parseOcrInt(m.group(1)!);
        final maximum = _parseOcrInt(m.group(2)!);
        if (maximum > 0 && current <= maximum) return current;
      }
    }
    return null;
  }

  Future<TaskExecution> runQuickResourceTask({
    required String task,
    required int limit,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    final label = foldVietnamese(task);
    final trade = label == 'thong thuong';
    if ((!trade && label != 'thao phat') ||
        limit <= 0 || !await _openCityTask(task)) {
      return uncertain();
    }
    final progressPattern = trade
        ? RegExp(r'^([0-9Oo]+)\s*[.．]\s*[^0-9\s]')
        : RegExp(r'^vong thu\s*([0-9Oo]+)$');
    Iterable<GameText> markers(List<GameText> screen) => screen.where(
      (item) => progressPattern.hasMatch(foldVietnamese(item.text)),
    );
    bool hasMap(List<GameText> screen) =>
        _hasLabels(screen, trade ? ['Thoát', 'Quy Tắc'] : [task]);
    final prompt = trade
        ? 'hay chon cu diem muon day toi'
        : 'hay chon so luot ma ban muon day toi';
    final costLabel = trade ? 'tieu hao ngan luong' : 'binh linh tieu hao';
    final sliderOffset = trade ? 0.72 : 0.75;
    final rewardPattern = trade
        ? RegExp(r'^thong thuong thanh cong\s+([0-9Oo]+)\s+quoc gia')
        : RegExp(r'^thao phat nhanh\s+([0-9Oo]+)\s+luot pham nhan');

    Future<TaskExecution> exitUncertain() async {
      await _returnFromCityTask(trade ? () => tapText('Thoát') : tapGameBack);
      return uncertain();
    }

    final start = await _waitForScreen(
      (items) => hasMap(items) && markers(items).length == 1,
    );
    final stage = markers(start);
    if (stage.length != 1) return exitUncertain();
    final heading = stage.single;
    final round = _parseOcrInt(progressPattern.firstMatch(foldVietnamese(heading.text))!.group(1)!);
    // On Thảo Phạt, stages reset to Vòng thứ 1 daily and the quick-run slider targets
    // an absolute round number (minimum = current round). If round > limit, the daily
    // configured rounds are already done — exit cleanly without wasting soldiers.
    if (!trade && round > limit) {
      final returned = await _returnFromCityTask(tapGameBack);
      return (
        outcome: returned ? TaskOutcome.noFreeAttempts : _uncertainOutcome,
        confirmedAttempts: 0,
      );
    }
    final quickButtons = start.where((item) =>
        item.x < heading.x && item.y > heading.y &&
        foldVietnamese(item.text) == '$label nhanh');
    GameText? open = quickButtons.length == 1 ? quickButtons.single : null;
    if (open == null && quickButtons.isEmpty) {
      final bottoms = start.where((item) =>
          item.x < heading.x && item.y > heading.y && foldVietnamese(item.text) == 'nhanh');
      if (bottoms.length == 1) {
        final bottom = bottoms.single;
        final maxDy = (bottom.height * 6.5).clamp(90.0, 220.0);
        final maxDx = (bottom.height * 4.5).clamp(70.0, 180.0);
        final above = start.where((item) =>
            item.y < bottom.y &&
            bottom.y - item.y <= maxDy &&
            (item.x - bottom.x).abs() <= maxDx).toList()
          ..sort((a, b) => a.y.compareTo(b.y));
        final joined = above.map((item) => foldVietnamese(item.text)).join(' ');
        if (joined.endsWith(label) ||
            containsText(joined, label) ||
            (trade && (joined.contains('thuong') || joined.contains('thong'))) ||
            (!trade && (joined.contains('thao') || joined.contains('phat')))) {
          open = bottom;
        }
      }
      // Fallback: bottom-left circular quick-run icon when ML Kit drops "nhanh" or merges lines.
      if (open == null) {
        final maxY = start.map((e) => e.y).reduce((a, b) => a > b ? a : b);
        final bottomLeft = start.where((item) {
          if (item.x >= heading.x * 0.55 || item.y < maxY * 0.82) return false;
          final f = foldVietnamese(item.text);
          return f.contains('nhanh') ||
              (trade && (f.contains('thong') || f.contains('thuong'))) ||
              (!trade && (f.contains('thao') || f.contains('phat')));
        }).toList();
        if (bottomLeft.isNotEmpty) {
          bottomLeft.sort((a, b) => b.y.compareTo(a.y));
          open = bottomLeft.first;
        }
      }
    }
    if (open == null || !await gameGesture(open.x, open.y)) return exitUncertain();

    selectionOf(List<GameText> items) => _resourceSelection(
      items, label: label, prompt: prompt, costLabel: costLabel,
    );
    // On Thông Thương, the slider value is the TARGET stage number (e.g. starting at
    // 11.Brunei, pushing 10 countries targets 11 + 10 - 1 = 20; at 1.Triều Tiên, 1 + 10 - 1 = 10).
    // On Thảo Phạt, the slider value is directly the number of turns (1..100).
    final targetTurns = trade ? (round + limit - 1) : limit;
    var screen = await _waitForScreen((items) => selectionOf(items) != null);
    var selection = selectionOf(screen);
    var currentTurns = selection?.turns ?? 0;
    var cappedAtSliderMax = false;
    while (!cancelled && selection != null && currentTurns != targetTurns) {
      final previous = currentTurns;
      final prevCost = selection.costValue;
      final increase = previous < targetTurns;
      final center = selection.confirm.x;
      final controlY = (selection.number.y + selection.cost.y) / 2;
      if (!increase && previous - targetTurns > 4) {
        // Default slider opens at 100; swipe thumb left to jump near minimum cleanly.
        final startThumbX = (selection.number.x).clamp(center * 0.45, center * 1.6);
        await gameGesture(
          startThumbX,
          controlY,
          endX: center * 0.41,
          endY: controlY,
          durationMs: 320,
          holdAtEnd: true,
        );
        screen = await _waitForScreen(
          (items) {
            final next = selectionOf(items);
            if (next == null) return false;
            return (next.turnsExplicit && next.turns < previous) ||
                next.costValue < prevCost;
          },
          timeout: const Duration(seconds: 4),
        );
        selection = selectionOf(screen);
        if (selection != null) {
          currentTurns = selection.turnsExplicit
              ? selection.turns
              : (selection.costValue < prevCost ? (trade ? round : 1) : previous);
        }
        continue;
      }
      final controlX = center * (increase ? 1 + sliderOffset : 1 - sliderOffset);
      if (!await gameGesture(controlX, controlY)) return exitUncertain();
      screen = await _waitForScreen(
        (items) {
          final next = selectionOf(items);
          if (next == null) return false;
          if (next.turnsExplicit) {
            return increase
                ? next.turns > previous && next.turns <= targetTurns
                : next.turns < previous && next.turns >= targetTurns;
          }
          // When ML Kit drops the tiny slider digit (e.g. "4"), confirm ±1 step via cost change.
          return increase
              ? next.costValue > prevCost
              : next.costValue < prevCost;
        },
        timeout: const Duration(seconds: 4),
      );
      selection = selectionOf(screen);
      if (selection != null) {
        currentTurns = selection.turnsExplicit
            ? selection.turns
            : (previous + (increase ? 1 : -1));
      } else if (increase && !cancelled) {
        // Re-scan once: if the slider stayed at the exact same turn value, the game's
        // quick-run cap (e.g. max unlocked Thông Thương stage or remaining turns) was reached.
        final check = await _waitForScreen(
          (items) => selectionOf(items) != null,
          timeout: const Duration(seconds: 2),
        );
        final stuck = selectionOf(check);
        if (stuck != null && stuck.turns == previous && previous >= (trade ? round : 1)) {
          selection = stuck;
          currentTurns = stuck.turns;
          cappedAtSliderMax = true;
          break;
        }
      }
    }
    final readyToConfirm = selection != null &&
        selection.affordable &&
        (currentTurns == targetTurns ||
            (cappedAtSliderMax && currentTurns >= (trade ? round : 1)));
    if (!readyToConfirm ||
        !await gameGesture(selection.confirm.x, selection.confirm.y)) {
      return exitUncertain();
    }

    final result = await _waitForScreen((items) => items.any(
      (item) => rewardPattern.hasMatch(foldVietnamese(item.text)),
    ));
    final rewards = result
        .map((item) => rewardPattern.firstMatch(foldVietnamese(item.text)))
        .whereType<RegExpMatch>();
    if (rewards.length != 1) return uncertain();
    final actual = _parseOcrInt(rewards.single.group(1)!);
    if (actual <= 0 || actual > limit) return uncertain();
    count = actual;
    if (!await gameGesture(heading.x, open.y * 0.9)) return uncertain();
    final settled = await _waitForScreen((items) {
          if (!hasMap(items) || markers(items).length != 1) return false;
          if (!items.every((item) => !rewardPattern.hasMatch(foldVietnamese(item.text)))) {
            return false;
          }
          final nextRound = _parseOcrInt(progressPattern.firstMatch(
            foldVietnamese(markers(items).single.text),
          )!.group(1)!);
          return trade ? nextRound == round + actual : nextRound >= round;
        });
    if (settled.isEmpty) return exitUncertain();
    var returned = await _returnFromCityTask(
      trade ? () => tapText('Thoát') : tapGameBack,
    );
    if (!returned && trade && !cancelled) {
      // On 1080p screens "Thoát" text center sits slightly left of the clickable orange
      // back arrow; fall back to tapGameBack() which taps the arrow cleanly.
      returned = await _returnFromCityTask(tapGameBack);
    }
    if (!returned) return uncertain();
    return (
      outcome: (count == limit || cappedAtSliderMax)
          ? TaskOutcome.completed
          : _uncertainOutcome,
      confirmedAttempts: count,
    );
  }

  ({
    int turns,
    bool turnsExplicit,
    double costValue,
    GameText number,
    GameText cost,
    GameText confirm,
    bool affordable,
  })?
      _resourceSelection(
    List<GameText> screen, {
    required String label,
    required String prompt,
    required String costLabel,
  }) {
    final hasModalTitle = screen.any(
      (item) =>
          foldVietnamese(item.text)
              .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
              .trim() ==
          '$label nhanh',
    );
    if (!hasModalTitle) return null;
    final instructions = screen.where((item) {
      final f = foldVietnamese(item.text);
      return f.startsWith(prompt) ||
          f.contains('muon day toi') ||
          f.contains('cu diem muon') ||
          f.contains('cu dem muon') ||
          f.contains('so luot ma ban muon');
    });
    if (instructions.length != 1) return null;
    final costPattern = RegExp(
      '^${RegExp.escape(costLabel)}'
      r'\s*:\s*([0-9]+(?:\s*[.,]+\s*[0-9]+)?\s*[kmbt]?)\s*/\s*'
      r'([0-9]+(?:\s*[.,]+\s*[0-9]+)?\s*[kmbt]?)$',
    );
    GameText? cost;
    RegExpMatch? amounts;
    final costs = screen.where((item) => costPattern.hasMatch(foldVietnamese(item.text)));
    if (costs.length == 1) {
      cost = costs.single;
      amounts = costPattern.firstMatch(foldVietnamese(cost.text))!;
    } else {
      // Handle ML Kit splitting colored cost digits from the white label on the same row
      // (e.g. "Tiêu hao Ngân lượng:" + "780000" + "/20.622b").
      final labelRow = screen.where((item) =>
          item.y > instructions.single.y &&
          foldVietnamese(item.text).startsWith(costLabel)).firstOrNull;
      if (labelRow != null) {
        final rowItems = screen
            .where((item) => (item.y - labelRow.y).abs() <= labelRow.height * 1.4)
            .toList()
          ..sort((a, b) => a.x.compareTo(b.x));
        final merged = rowItems.map((e) => foldVietnamese(e.text)).join(' ');
        final m = costPattern.firstMatch(merged);
        if (m != null) {
          cost = GameText.fromMap({
            'text': merged,
            'left': rowItems.first.left,
            'top': labelRow.y - labelRow.height / 2,
            'right': rowItems.last.right,
            'bottom': labelRow.y + labelRow.height / 2,
          });
          amounts = m;
        }
      }
    }
    if (cost == null || amounts == null) return null;
    final numbers = screen.where((item) =>
        item.y > instructions.single.y && item.y < cost!.y &&
        RegExp(r'^[0-9]+$').hasMatch(foldVietnamese(item.text)));
    final confirms = screen.where((item) =>
        item.y > cost!.y && item.y - cost.y <= 10 * cost.height &&
        (item.x - cost.x).abs() <= 4 * cost.height &&
        foldVietnamese(item.text) == label);
    if (confirms.length != 1) return null;
    if (numbers.length > 1) return null;
    double amount(String value) {
      final trimmed = value.trim();
      final unit = trimmed.split('').last;
      final scale = {'k': 1e3, 'm': 1e6, 'b': 1e9, 't': 1e12}[unit];
      final digits = scale == null ? trimmed : trimmed.substring(0, trimmed.length - 1);
      final normalizedDigits = digits
          .replaceAll(RegExp(r'\s+'), '')
          .replaceAll(RegExp(r'[.,]+'), '.');
      return double.parse(normalizedDigits) * (scale ?? 1);
    }
    final costVal = amount(amounts.group(1)!);
    final stockVal = amount(amounts.group(2)!);
    // On 720p-scaled FHD+ screens, ML Kit can miss the tiny single-digit "1" inside
    // the slider thumb while reading prompt, cost, "+" and confirm cleanly; default to 1.
    final numberItem = numbers.length == 1
        ? numbers.single
        : GameText.fromMap({
            'text': '1',
            'left': confirms.single.x - 20,
            'top': (instructions.single.y + cost.y) / 2 - 16,
            'right': confirms.single.x + 20,
            'bottom': (instructions.single.y + cost.y) / 2 + 16,
          });
    return (
      turns: numbers.length == 1 ? int.parse(normalize(numbers.single.text)) : 1,
      turnsExplicit: numbers.length == 1,
      costValue: costVal,
      number: numberItem,
      cost: cost,
      confirm: confirms.single,
      affordable: costVal <= stockVal,
    );
  }

  Future<TaskExecution> runVisits({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    Future<TaskExecution> exitUncertain() async {
      await _returnFromCityTask(tapGameBack);
      return uncertain();
    }
    if (!await _openCityTask('Thăm hỏi')) return uncertain();

    var screen = await _waitForScreen((items) => _visitStamina(items) != null);
    while (!cancelled) {
      final stamina = _visitStamina(screen);
      if (stamina == null) return exitUncertain();
      if (stamina == 0) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (
          outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
          confirmedAttempts: count,
        );
      }
      var button = _quickVisitButton(screen);
      if (button == null) {
        final toggles = screen.where(
          (item) => foldVietnamese(item.text).startsWith('tham nhanh'),
        );
        if (toggles.length == 1 && _hasLabels(screen, ['Thăm'])) {
          final toggle = toggles.single;
          final checkboxX = toggle.x - (toggle.right - toggle.x) - 1.8 * toggle.height;
          if (checkboxX <= 0 || !await gameGesture(checkboxX, toggle.y)) {
            return exitUncertain();
          }
          screen = await _waitForScreen((items) =>
              _visitStamina(items) == stamina && _quickVisitButton(items) != null);
          button = _quickVisitButton(screen);
        }
      }
      // VIP0 fallback: tap direct "Thăm" button when "Thăm nhanh" is absent.
      button ??= (screen
          .where((item) => foldVietnamese(item.text) == 'tham')
          .toList()
        ..sort((a, b) => b.y.compareTo(a.y)))
          .firstOrNull;
      if (button == null || !await gameGesture(button.x, button.y)) {
        return exitUncertain();
      }
      bool hasSpendPrompt(List<GameText> items) {
        // On 1080p screens the exhausted bottom-right button splits across 2 lines:
        // "Hồi phục" + "thể lực" — that is normal stamina=0 UI, NOT a spend prompt!
        final hasStaminaLabel =
            items.any((o) => containsText(o.text, 'the luc'));
        return items.any(
          (item) =>
              containsText(item.text, 'nguyen bao') ||
              containsText(item.text, 'mua') ||
              (containsText(item.text, 'hoi phuc') &&
                  !containsText(item.text, 'hoi phuc the luc') &&
                  !hasStaminaLabel),
        );
      }
      bool hasRewardOverlay(List<GameText> items) => items.any((item) {
            final t = foldVietnamese(item.text);
            return containsText(t, 'chuc mung') ||
                containsText(t, 'nhan duoc') ||
                containsText(t, 'do than mat +') ||
                containsText(t, 'ngan luong +') ||
                containsText(t, 'luong thuc +') ||
                containsText(t, 'binh linh +');
          });
      screen = await _waitForScreen(
        (items) =>
            (_visitStamina(items) != null &&
                _visitStamina(items)! < stamina &&
                !hasRewardOverlay(items)) ||
            (items.isNotEmpty &&
                hasRewardOverlay(items)) ||
            (_visitStamina(items) == null &&
                items.isNotEmpty &&
                !_isNetworkRetryDialog(items) &&
                !hasSpendPrompt(items)),
        timeout: const Duration(seconds: 6),
      );
      for (var dismiss = 0;
          dismiss < 3 &&
              !cancelled &&
              (hasRewardOverlay(screen) ||
                  _visitStamina(screen) == null ||
                  _visitStamina(screen)! >= stamina);
          dismiss++) {
        if (hasSpendPrompt(screen)) {
          await _cancelSpendDialogIfPresent(screen);
          return exitUncertain();
        }
        if (screen.any((item) => foldVietnamese(item.text) == 'nhan')) {
          await tapRecognizedText(screen, 'Nhận');
        } else if (_hasLabels(screen, ['Xác nhận']) &&
            !_hasGeneralSpendGuard(screen)) {
          await tapRecognizedText(screen, 'Xác nhận');
        } else {
          // Dismiss the post-visit reward/completion overlay by tapping blank space.
          await gameGesture(button.x, button.y * 0.90);
        }
        screen = await _waitForScreen(
          (items) =>
              (_visitStamina(items) != null &&
                  _visitStamina(items)! < stamina &&
                  !hasRewardOverlay(items)) ||
              (hasRewardOverlay(items)) ||
              (_visitStamina(items) == null &&
                  items.isNotEmpty &&
                  !_isNetworkRetryDialog(items)),
          timeout: const Duration(seconds: 4),
        );
      }
      final remaining = _visitStamina(screen);
      if (remaining == null || remaining >= stamina) return exitUncertain();
      count += stamina - remaining;
    }
    return exitUncertain();
  }

  GameText? _quickVisitButton(List<GameText> screen) {
    final labels = screen
        .where((item) => foldVietnamese(item.text).startsWith('tham nhanh'))
        .toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    if (labels.length < 2) return null;
    final toggle = labels.first;
    final button = labels.last;
    return button.x - toggle.x > 4 * toggle.height &&
            (button.y - toggle.y).abs() <= 2 * toggle.height
        ? button
        : null;
  }

  int? _visitStamina(List<GameText> screen) {
    final onVisitScreen =
        screen.any((item) => containsText(item.text, 'tham hoi')) ||
        (screen.any((item) => containsText(item.text, 'the luc')) &&
            (screen.any((item) => containsText(item.text, 'van the')) ||
                screen.any((item) => matchesText(item.text, 'thăm')) ||
                screen.any((item) => containsText(item.text, 'tham nhanh'))));
    if (!onVisitScreen) {
      return null;
    }
    final refill = screen.any((item) => containsText(item.text, 'hoi phuc'));
    final inlineTimer = RegExp(r'the luc\s*:\s*[0-9Oo]{1,2}\s*:\s*[0-9Oo]{2}\s*:\s*[0-9Oo]{2}');
    final standaloneTimer = RegExp(r'\b[0-9Oo]{1,2}\s*:\s*[0-9Oo]{2}\s*:\s*[0-9Oo]{2}\b');
    final zeroRatio = RegExp(r'\b[0Oo]\s*[/|\\]\s*[1-9][0-9Oo]*\b');
    if (refill) {
      final hasTimerOrZero = screen.any((item) {
        final f = foldVietnamese(item.text);
        return inlineTimer.hasMatch(f) ||
            standaloneTimer.hasMatch(f) ||
            zeroRatio.hasMatch(f);
      });
      return hasTimerOrZero ? 0 : null;
    }
    final ratio = RegExp(r'the luc\s*:?\s*([0-9Oo]+)\s*[/|\\]\s*([0-9Oo]+)');
    final rows = screen
        .map((item) => ratio.firstMatch(foldVietnamese(item.text)))
        .whereType<RegExpMatch>();
    if (rows.length == 1) {
      final current = _parseOcrInt(rows.single.group(1)!);
      final maximum = _parseOcrInt(rows.single.group(2)!);
      return maximum > 0 && current <= maximum ? current : null;
    }
    // Support split OCR: "Thể lực:" label paired with nearby "X/Y" token.
    final staminaLabels = screen.where((item) => containsText(item.text, 'the luc'));
    final splitRatio = RegExp(r'^([0-9Oo]+)\s*[/|\\]\s*([0-9Oo]+)$');
    for (final anchor in staminaLabels) {
      final nearby = screen.where((item) {
        if (item == anchor) return false;
        if ((item.y - anchor.y).abs() > 2.5 * anchor.height) return false;
        if (item.x < anchor.left) return false;
        return splitRatio.hasMatch(foldVietnamese(item.text));
      }).toList();
      if (nearby.length == 1) {
        final m = splitRatio.firstMatch(foldVietnamese(nearby.single.text))!;
        final current = _parseOcrInt(m.group(1)!);
        final maximum = _parseOcrInt(m.group(2)!);
        if (maximum > 0 && current <= maximum) return current;
      }
    }
    return null;
  }

  Future<TaskExecution> collectRankingWorship({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask('Xếp Hạng', aliases: const ['Bảng xếp hạng'])) {
      return uncertain();
    }

    bool isRankingHub(List<GameText> items) =>
        !_hasLabels(items, ['BXH Server']) &&
        !_hasLabels(items, ['BXH Liên Server']) &&
        !_hasLabels(items, ['Tên người chơi']) &&
        !_hasLabels(items, ['Bảng Thế Lực']) &&
        _hasLabels(items, ['BXH']) &&
        (_hasLabels(items, ['Server']) ||
            _hasLabels(items, ['Liên Server']) ||
            _hasLabels(items, ['Sử Sách']) ||
            items.any((i) => foldVietnamese(i.text) == 'senver'));
    bool isWorshipBtn(GameText item) {
      final t = foldVietnamese(item.text);
      return t == 'mo bai' ||
          t == 'da mo bai' ||
          t == 'thinh an' ||
          t == 'bai nhanh' ||
          t == 'da bai' ||
          RegExp(r'^(?:da\s*)?(?:mo\s*)?b[ao][ij](?:\s*nhanh)?$').hasMatch(t);
    }
    bool isWorshipCutscene(List<GameText> items) =>
        items.isNotEmpty &&
        !_hasLabels(items, ['BXH Server']) &&
        !_hasLabels(items, ['BXH Liên Server']) &&
        !_hasLabels(items, ['Tên người chơi']) &&
        items.any((i) {
          final t = foldVietnamese(i.text);
          return RegExp(r'^b[ao]ng\s+.+-\s*\d+').hasMatch(t) ||
              t.contains('mot chut qua nho') ||
              t.contains('ngai va ta la quan') ||
              t.contains('nguyen bao') ||
              t.contains('chinh tich +') ||
              t.contains('chuc mung') ||
              t.contains('nhan duoc');
        });
    bool isRankingScreen(List<GameText> items) =>
        !isWorshipCutscene(items) &&
        (_hasLabels(items, ['Bảng xếp hạng']) ||
            _hasLabels(items, ['BXH Server']) ||
            _hasLabels(items, ['BXH Liên Server']) ||
            _hasLabels(items, ['Bảng Thế Lực']) ||
            _hasLabels(items, ['Bảng Ải']) ||
            _hasLabels(items, ['Bảng Thân Mật']) ||
            _hasLabels(items, ['Thế Lực Liên Server']));

    var screen = await _waitForScreen((items) =>
        isRankingHub(items) ||
        (isRankingScreen(items) && items.any(isWorshipBtn)));
    if (screen.isEmpty) return uncertain();

    Future<bool> worshipCurrentBoard(List<GameText> board) async {
      final quickWorship = board.where(
        (item) => foldVietnamese(item.text) == 'bai nhanh',
      ).toList();
      if (quickWorship.length == 1) {
        final btn = quickWorship.single;
        if (!await gameGesture(btn.x, btn.y)) return false;
        await Future<void>.delayed(const Duration(milliseconds: 800));
        // Wait specifically for worship cutscene or Đã Bái (never trigger early on 1-frame OCR drop of Bái nhanh).
        var cur = await _waitForScreen(
          (items) =>
              isWorshipCutscene(items) ||
              items.any((i) {
                final t = foldVietnamese(i.text);
                return t == 'da bai' || t == 'da mo bai';
              }),
          timeout: const Duration(seconds: 6),
        );
        // Grayed-out Bái nhanh leaves the label visible with no popup when already claimed today.
        if (cur.isEmpty) return true;
        // Bái nhanh plays a 3-card worship cutscene (Bảng Thế Lực -> Bảng Ải -> Bảng Thân Mật),
        // requiring ~2 taps per card to reveal KNB and advance back to BXH Server.
        for (var tapIdx = 0; tapIdx < 24 && !cancelled; tapIdx++) {
          if (isRankingScreen(cur) && !isWorshipCutscene(cur)) break;
          await gameGesture(btn.x * 0.60, btn.y * 0.45);
          await Future<void>.delayed(const Duration(milliseconds: 550));
          cur = await _waitForScreen(
            (items) => isRankingScreen(items) || isWorshipCutscene(items),
            timeout: const Duration(seconds: 3),
          );
          if (cur.isEmpty) {
            // Cutscene may still be transitioning between cards; tap once more before giving up.
            await gameGesture(btn.x * 0.60, btn.y * 0.45);
            await Future<void>.delayed(const Duration(milliseconds: 500));
            cur = await _waitForScreen(
              (items) => isRankingScreen(items) || isWorshipCutscene(items),
              timeout: const Duration(seconds: 3),
            );
            if (cur.isEmpty) break;
          }
        }
        count++;
        return true;
      }
      final tabNames = ['Bảng Thế Lực', 'Bảng Ải', 'Bảng Thân Mật'];
      final visitedTabs = <String>{};
      var current = board;
      while (!cancelled) {
        final worship = current.where((item) {
          final t = foldVietnamese(item.text);
          return t == 'mo bai' || t == 'thinh an';
        }).toList();
        if (worship.length == 1) {
          final btn = worship.single;
          if (!await gameGesture(btn.x, btn.y)) return false;
          await Future<void>.delayed(const Duration(milliseconds: 550));
          var after = await _waitForScreen((items) =>
              items.any((i) {
                final t = foldVietnamese(i.text);
                return t == 'da mo bai' || t == 'da bai';
              }) ||
              isWorshipCutscene(items));
          if (after.isEmpty) return false;
          for (var tapIdx = 0;
              tapIdx < 6 && !cancelled && isWorshipCutscene(after);
              tapIdx++) {
            await gameGesture(btn.x * 0.60, btn.y * 0.45);
            await Future<void>.delayed(const Duration(milliseconds: 550));
            after = await _waitForScreen(
              (items) =>
                  items.any((i) {
                    final t = foldVietnamese(i.text);
                    return t == 'da mo bai' || t == 'da bai';
                  }) ||
                  isWorshipCutscene(items),
              timeout: const Duration(seconds: 3),
            );
            if (after.isEmpty) return false;
          }
          current = after;
          count++;
        }

        final nextTab = tabNames.firstWhere(
          (name) =>
              !visitedTabs.contains(name) && _hasLabels(current, [name]),
          orElse: () => '',
        );
        if (nextTab.isEmpty) break;
        visitedTabs.add(nextTab);
        if (!await tapRecognizedText(current, nextTab)) break;
        await Future<void>.delayed(const Duration(milliseconds: 450));
        final switched = await _waitForScreen(
          (items) => isRankingScreen(items) && items.any(isWorshipBtn),
        );
        if (switched.isEmpty) break;
        current = switched;
      }
      return true;
    }

    var enteredFromHub = false;
    if (isRankingHub(screen)) {
      enteredFromHub = true;
      for (final section in const ['Server', 'Liên Server']) {
        final hub = section == 'Server'
            ? screen
            : await _waitForScreen(isRankingHub, timeout: const Duration(seconds: 4));
        if (!isRankingHub(hub)) break;
        if (!await tapRecognizedText(hub, section)) {
          if (section == 'Liên Server' && count > 0) break;
          await _returnFromCityTask(tapGameBack);
          return uncertain();
        }
        final board = await _waitForScreen(
          (items) => isRankingScreen(items) && items.any(isWorshipBtn),
          timeout: const Duration(seconds: 5),
        );
        if (board.isEmpty) {
          // Section may be locked or have no worship button; always exit cleanly back to Hub!
          await tapGameBack();
          await _waitForScreen(isRankingHub, timeout: const Duration(seconds: 4));
          if (section == 'Liên Server') break;
          continue;
        }
        final ok = await worshipCurrentBoard(board);
        // If a slow worship cutscene just started, tap through its cards before backing out to Hub.
        for (var cardTry = 0; cardTry < 10 && !cancelled; cardTry++) {
          final check = await safeScan();
          if (!isWorshipCutscene(check)) break;
          final maxR = check.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = check.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          await gameGesture((maxR * 0.5).clamp(240.0, 540.0), maxY * 0.55);
          await Future<void>.delayed(const Duration(milliseconds: 550));
        }
        await tapGameBack();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        bool exitedSection(List<GameText> items) =>
            isRankingHub(items) ||
            (section == 'Liên Server' &&
                _hasLabels(items, ['Về Phủ', 'Kinh Thành']));
        var backToHub = await _waitForScreen(
          exitedSection,
          timeout: const Duration(seconds: 4),
        );
        if (backToHub.isEmpty && !cancelled) {
          // A lingering Liên Server worship card or slightly off back-button hit
          // may have swallowed the first back tap; retry tapGameBack then systemBack.
          await tapGameBack();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          backToHub = await _waitForScreen(
            (items) =>
                isRankingHub(items) || _hasLabels(items, ['Về Phủ', 'Kinh Thành']),
            timeout: const Duration(seconds: 3),
          );
          if (backToHub.isEmpty && !cancelled) {
            await systemBack();
            await Future<void>.delayed(const Duration(milliseconds: 500));
            backToHub = await _waitForScreen(
              (items) =>
                  isRankingHub(items) || _hasLabels(items, ['Về Phủ', 'Kinh Thành']),
              timeout: const Duration(seconds: 3),
            );
          }
        }
        if (_hasLabels(backToHub, ['Về Phủ', 'Kinh Thành'])) {
          if (count > 0 || section == 'Liên Server') break;
          await _returnFromCityTask(tapGameBack);
          return uncertain();
        }
        if (!ok || backToHub.isEmpty) {
          if (count > 0 && backToHub.isNotEmpty) continue;
          final returnedCleanly = await _returnFromCityTask(tapGameBack);
          if (count > 0 && returnedCleanly) {
            return (outcome: TaskOutcome.completed, confirmedAttempts: count);
          }
          return uncertain();
        }
      }
    } else {
      if (!await worshipCurrentBoard(screen)) {
        await _returnFromCityTask(tapGameBack);
        return uncertain();
      }
    }
    if (enteredFromHub) {
      // Hub already active after exiting the final section.
    }
    if (!await _returnFromCityTask(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  Future<TaskExecution> collectDailyMail({
    required Future<bool> Function() tapGameBack,
    Future<bool> Function()? closeDialog,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    var home = await _waitForScreen(
      (items) => _isEstateHome(items) || _hasLabels(items, ['Về Phủ', 'Kinh Thành']),
    );
    if (_hasLabels(home, ['Về Phủ', 'Kinh Thành']) && !_isEstateHome(home)) {
      if (!await tapRecognizedText(home, 'Về Phủ')) return uncertain();
      home = await _waitForScreen(_isEstateHome);
    }
    if (home.isEmpty || !_isEstateHome(home)) return uncertain();
    final mailMatches = _resolveLabelMatches(home, 'Hòm Thư');
    final mailBtn = mailMatches.isNotEmpty
        ? [(x: mailMatches.first.tapX, y: mailMatches.first.tapY)]
        : home
            .where((item) {
              final t = foldVietnamese(item.text);
              return t == 'thu' || t == 'hom thu' || t == 'homthu';
            })
            .map((item) => (x: item.x, y: item.y))
            .toList();
    ({double x, double y})? mailTarget;
    if (mailBtn.length == 1) {
      mailTarget = mailBtn.single;
    } else {
      // Fallback: Hòm Thư icon sits on the left rail between Tiểu Sư Gia and Đạo Cụ.
      final tsg = _resolveLabelMatches(home, 'Tiểu Sư Gia').firstOrNull?.item;
      final bag = _resolveLabelMatches(home, 'Đạo Cụ').firstOrNull?.item;
      final exit = _resolveLabelMatches(home, 'Xuất Phủ').firstOrNull?.item;
      final footer = home.where((i) =>
          containsText(i.text, 'phu trach') || containsText(i.text, 'kinh thanh')).toList();
      final maxR = home.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final width = exit != null && exit.right > 0 ? exit.right * 1.02 : (maxR > 480 ? maxR : 720.0);
      if (tsg != null && bag != null && bag.y > tsg.y) {
        mailTarget = (x: (tsg.x + bag.x) / 2, y: (tsg.y + bag.y) / 2);
      } else if (bag != null) {
        mailTarget = (x: bag.x, y: (bag.y - width * 0.165).clamp(200.0, bag.y - 60.0));
      } else if (footer.isNotEmpty) {
        final footerY = footer.map((e) => e.y).reduce((a, b) => a > b ? a : b);
        mailTarget = (x: width * 0.085, y: (footerY - width * 0.57).clamp(300.0, footerY - 120.0));
      }
    }
    if (mailTarget == null || !await gameGesture(mailTarget.x, mailTarget.y)) {
      return uncertain();
    }

    bool isMailScreen(List<GameText> items) =>
        _hasLabels(items, ['Thư tín']) ||
        _hasLabels(items, ['Thư']) ||
        _hasLabels(items, ['Hòm thư']);
    bool isMailDetail(List<GameText> items) =>
        _hasLabels(items, ['Nội dung thư']);
    final emptyCountPattern = RegExp(r'^thu hien tai\s*:\s*0\s*/');

    Future<bool> closeModal(List<GameText> modal) async {
      final headers = modal.where((i) {
        final t = foldVietnamese(i.text);
        return t == 'thu tin' || t == 'noi dung thu';
      }).toList();
      final wasDetail = isMailDetail(modal);
      bool modalClosed(List<GameText> items) =>
          wasDetail ? !isMailDetail(items) : !_hasLabels(items, ['Thư tín']);

      if (closeDialog != null && await closeDialog()) {
        final after = await _waitForScreen(
          modalClosed,
          timeout: const Duration(milliseconds: 1600),
        );
        if (after.isNotEmpty) return true;
      }
      if (headers.isNotEmpty) {
        final h = headers.first;
        final exit = _resolveLabelMatches(modal, 'Xuất Phủ').firstOrNull?.item;
        final maxR = modal.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final width = exit != null && exit.right > 0
            ? exit.right * 1.02
            : (maxR > 480 ? maxR : 720.0);
        // Verified red X position on Thư tín & Nội dung thư headers is at ~91.5% screen width.
        if (await gameGesture(width * 0.915, h.y)) {
          final after = await _waitForScreen(
            modalClosed,
            timeout: const Duration(milliseconds: 2200),
          );
          if (after.isNotEmpty) return true;
        }
      }
      return tapGameBack();
    }

    var screen = await _waitForScreen((items) =>
        isMailScreen(items) &&
        items.any((i) {
          final t = foldVietnamese(i.text);
          return t == 'nhan nhanh' ||
              t == 'nhan het' ||
              t.contains('chua co thu') ||
              t.contains('khong co thu') ||
              t.startsWith('thu hien tai');
        }));
    if (screen.isEmpty) {
      final cur = await safeScan();
      if (isMailScreen(cur) || isMailDetail(cur)) {
        await closeModal(cur);
        await _waitForScreen(_isEstateHome, timeout: const Duration(seconds: 4));
      }
      return uncertain();
    }

    final claimBtns = screen.where((item) {
      final t = foldVietnamese(item.text);
      return t == 'nhan nhanh' ||
          t == 'nhan het' ||
          t == 'nhan tat ca' ||
          t == 'nhan toan bo';
    }).toList();
    if (claimBtns.length == 1) {
      final btn = claimBtns.single;
      if (!await gameGesture(btn.x, btn.y)) return uncertain();
      await Future<void>.delayed(const Duration(milliseconds: 550));
      final done = await _waitForScreen((items) =>
          isMailScreen(items) &&
          !items.any((i) {
            final t = foldVietnamese(i.text);
            return t == 'nhan nhanh' ||
                t == 'nhan het' ||
                t == 'nhan tat ca' ||
                t == 'nhan toan bo';
          }));
      if (done.isEmpty) return uncertain();
      count = 1;
    } else if (_hasLabels(screen, ['Thư tín']) &&
        !screen.any((i) => emptyCountPattern.hasMatch(foldVietnamese(i.text)))) {
      final skippedKeys = <String>{};
      for (var step = 0; step < 25 && !cancelled; step++) {
        if (!_hasLabels(screen, ['Thư tín'])) break;
        if (screen.any((i) => emptyCountPattern.hasMatch(foldVietnamese(i.text)))) {
          break;
        }
        final headerY = screen
            .where((h) => matchesText(h.text, 'thư tín'))
            .first
            .y;
        final readStamps = screen.where((item) {
          final t = foldVietnamese(item.text);
          return t == 'da xem' || t == 'da linh' || t == 'da inh' || t == 'da doc';
        }).toList();
        final mailRows = screen.where((item) {
          final t = foldVietnamese(item.text);
          if (item.y <= headerY) return false;
          if (!(t.startsWith('[') || t.contains('thong bao'))) return false;
          if (t.contains('thu tin')) return false;
          // "Đã xem" / "Đã lĩnh" sits on the same row or just below the mail title (never above it).
          final alreadyRead = readStamps.any(
            (stamp) => stamp.y >= item.y - 20 && stamp.y <= item.y + 100,
          );
          if (alreadyRead) return false;
          final key = '$t@${(item.y / 45).round()}';
          return !skippedKeys.contains(key);
        }).toList()
          ..sort((a, b) => a.y.compareTo(b.y));
        if (mailRows.isEmpty) break;

        final row = mailRows.first;
        final rowKey = '${foldVietnamese(row.text)}@${(row.y / 45).round()}';
        if (!await gameGesture(row.x, row.y)) break;
        final detail = await _waitForScreen(
          isMailDetail,
          timeout: const Duration(seconds: 5),
        );
        if (detail.isEmpty) break;
        final detailHeaderY = detail
            .where((h) => matchesText(h.text, 'nội dung thư'))
            .firstOrNull
            ?.y ?? 0.0;
        final claimButton = detail.where((item) {
          if (item.y <= detailHeaderY) return false;
          // Match standalone claim buttons only — never match "nhân" inside "[Thư cá nhân]" or "Đại Nhân".
          return matchesText(item.text, 'nhận') ||
              matchesText(item.text, 'nhận thưởng') ||
              matchesText(item.text, 'lĩnh') ||
              matchesText(item.text, 'lĩnh thưởng');
        }).firstOrNull;
        if (claimButton != null && await gameGesture(claimButton.x, claimButton.y)) {
          count++;
          await Future<void>.delayed(const Duration(milliseconds: 500));
          final post = await _waitForScreen(
            (items) => isMailScreen(items) || isMailDetail(items),
            timeout: const Duration(seconds: 5),
          );
          if (isMailDetail(post)) {
            await closeModal(post);
            screen = await _waitForScreen(isMailScreen);
          } else if (post.isNotEmpty) {
            screen = post;
          }
        } else {
          skippedKeys.add(rowKey);
          await closeModal(detail);
          screen = await _waitForScreen(isMailScreen);
        }
      }
    }

    if (_hasLabels(screen, ['Thư tín'])) {
      if (!await closeModal(screen)) return uncertain();
    } else {
      if (!await tapGameBack()) return uncertain();
    }
    if ((await _waitForScreen(_isEstateHome)).isEmpty) {
      return uncertain();
    }
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  List<String> _extractLibraryRetainers(List<GameText> screen, GameText header) {
    const ignored = {
      'thu vien',
      'nhan',
      'nhan nhanh',
      'hoan thanh',
      'hoc nhanh',
      'hoc tap nhanh',
      'hoc lai',
      'hoc tap',
      'chon mon khach',
      'phai',
      'phai di',
      'chon',
      'dang hoc',
      'vi tri',
      'cho trong',
      'mo rong',
      've phu',
      'thoat',
      'xac nhan',
      'huy',
    };
    final results = <String>[];
    final seen = <String>{};
    for (final item in screen) {
      if (item.y <= header.y) continue;
      final raw = item.text.trim();
      final folded = foldVietnamese(raw);
      if (raw.length < 2 || ignored.contains(folded)) continue;
      if (RegExp(r'^[0-9]{1,2}:[0-9]{2}:[0-9]{2}$').hasMatch(folded)) continue;
      if (RegExp(r'^[0-9\s/:.,+-]+$').hasMatch(folded)) continue;
      if (folded.contains('dang hoc') ||
          folded.contains('exp') ||
          folded.contains('ky nang') ||
          folded.contains('thu tich') ||
          folded.contains('tu chat') ||
          folded.contains('cho ngoi') ||
          folded.contains('mon khach')) {
        continue;
      }
      if (!RegExp(r'[a-z]').hasMatch(folded)) continue;
      if (seen.add(folded)) results.add(raw);
    }
    return results;
  }

  Future<TaskExecution> runLibraryStudy({
    required Future<bool> Function() tapGameBack,
    List<String> preferredRetainers = const [],
    Future<void> Function(List<String> retainers)? onRememberRetainers,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);

    bool isCityMap(List<GameText> items) =>
        _hasLabels(items, ['Về Phủ', 'Kinh Thành']);
    bool isSelectRetainerModal(List<GameText> items) =>
        _hasLabels(items, ['Xác định phái', 'Hủy']) ||
        items.any((i) => foldVietnamese(i.text).startsWith('cho da phai')) ||
        (_hasLabels(items, ['Chọn môn khách']) &&
            !_hasLabels(items, ['Học nhanh']) &&
            !_hasLabels(items, ['Học tập nhanh']) &&
            !_hasLabels(items, ['Hoàn thành nhanh']));
    bool isLibraryScreen(List<GameText> items) =>
        _hasLabels(items, ['Thư Viện']) &&
        !_isEstateHome(items) &&
        !isCityMap(items) &&
        !isSelectRetainerModal(items);

    var openedFromCity = false;
    final initial = await _waitForScreen((items) =>
        _isEstateHome(items) ||
        isCityMap(items) ||
        isLibraryScreen(items));
    if (initial.isEmpty) return uncertain();

    if (!isLibraryScreen(initial)) {
      if (_isEstateHome(initial)) {
        if (_hasLabels(initial, ['Thư Viện'])) {
          if (!await tapRecognizedText(initial, 'Thư Viện')) return uncertain();
        } else {
          openedFromCity = true;
          if (!await _openCityTask('Thư Viện')) return uncertain();
        }
      } else {
        openedFromCity = true;
        if (!await _openCityTask('Thư Viện')) return uncertain();
      }
    }

    bool isTimer(GameText item) =>
        RegExp(r'^[0-9]{2}:[0-9]{2}:[0-9]{2}$').hasMatch(foldVietnamese(item.text)) ||
        foldVietnamese(item.text).contains('dang hoc');

    var screen = await _waitForScreen(isLibraryScreen);
    if (screen.isEmpty) return uncertain();
    var quickTries = 0;
    final remembered = <String>[];
    final rememberedKeys = <String>{};
    for (final name in preferredRetainers) {
      final k = foldVietnamese(name);
      if (k.isNotEmpty && rememberedKeys.add(k)) remembered.add(name.trim());
    }
    final assignedThisRun = <String>{};
    var rememberedDirty = false;

    void captureRetainers(List<GameText> items, GameText header) {
      for (final name in _extractLibraryRetainers(items, header)) {
        final k = foldVietnamese(name);
        if (rememberedKeys.add(k)) {
          remembered.add(name);
          rememberedDirty = true;
        }
      }
    }

    for (var step = 0; step < 12 && !cancelled; step++) {
      final header = screen
          .where((item) => matchesText(item.text, 'thư viện'))
          .firstOrNull;
      if (header == null) return uncertain();
      captureRetainers(screen, header);

      List<GameText> buttonsNamed(Set<String> foldedLabels) => screen
          .where((item) =>
              item.y > header.y &&
              foldedLabels.contains(foldVietnamese(item.text)))
          .toList()
        ..sort((a, b) => a.y.compareTo(b.y));

      // 1. Claim completed study rewards first. Never tap 'Hoàn thành nhanh'
      //    unless finished ('Đã hoàn thành') seats exist, otherwise it asks to spend KNB.
      //    If 'Học tập nhanh' is already visible, completed seats were already cleared
      //    and any remaining 'Đã hoàn thành' text is just a fading reward animation.
      final hasQuickStudy = screen.any(
        (i) => foldVietnamese(i.text) == 'hoc tap nhanh',
      );
      final hasCompletedSeat = !hasQuickStudy &&
          screen.any(
            (i) => foldVietnamese(i.text) == 'da hoan thanh',
          );
      final claimBtns = buttonsNamed({
        'nhan nhanh',
        'hoan thanh',
        'nhan',
        if (hasCompletedSeat) 'hoan thanh nhanh',
        if (hasCompletedSeat) 'da hoan thanh',
      });
      if (claimBtns.isNotEmpty) {
        final btn = claimBtns.first;
        final tappedFinishQuick = foldVietnamese(btn.text) == 'hoan thanh nhanh';
        if (!await gameGesture(btn.x, btn.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 650));
        final afterClaim = await _waitForScreen((items) =>
            (isLibraryScreen(items) &&
                (!tappedFinishQuick ||
                    items.any((i) =>
                        foldVietnamese(i.text) == 'hoc tap nhanh') ||
                    !items.any((i) =>
                        foldVietnamese(i.text) == 'da hoan thanh'))) ||
            items.any((i) {
              final t = foldVietnamese(i.text);
              return t.contains('exp') ||
                  t.contains('ky nang') ||
                  t.contains('thu tich');
            }));
        if (afterClaim.isEmpty) return uncertain();
        if (!isLibraryScreen(afterClaim) ||
            (afterClaim.any((i) => foldVietnamese(i.text).contains('exp')) &&
                !afterClaim.any((i) => foldVietnamese(i.text) == 'hoc tap nhanh'))) {
          await gameGesture(header.x, header.y + 3 * header.height);
          await Future<void>.delayed(const Duration(milliseconds: 450));
          screen = await _waitForScreen(isLibraryScreen);
        } else {
          screen = afterClaim;
        }
        if (screen.isEmpty) return uncertain();
        quickTries = 0;
        count++;
        continue;
      }

      // 2. When the game shows 'Học tập nhanh' (which opens Chọn môn khách with
      //    previously studying retainers already pre-checked) or 'Học lại', use it!
      final quickBtns = buttonsNamed({'hoc lai', 'hoc nhanh', 'hoc tap nhanh'});
      final seatBtns = buttonsNamed({
        'chon mon khach',
        'hoc tap',
        'phai',
        'phai di',
      })
        ..addAll(screen.where(
          (item) => containsText(item.text, 'phai mon khach di hoc'),
        ));
      final hasActiveTimers = screen.where(isTimer).isNotEmpty;
      final useQuickButton = quickBtns.isNotEmpty &&
          quickTries < 2 &&
          (quickTries == 0 || !hasActiveTimers || seatBtns.isNotEmpty) &&
          (remembered.isEmpty ||
              seatBtns.isEmpty ||
              quickBtns.any((b) {
                final t = foldVietnamese(b.text);
                return t == 'hoc lai' || t == 'hoc tap nhanh';
              }));
      if (useQuickButton) {
        // If 'Thần tích' or floating EXP toast is still playing, let it clear before tapping Học tập nhanh.
        final hasFloatingToast = screen.any((i) {
          final t = foldVietnamese(i.text);
          return t.contains('than tich') ||
              t.contains('exp thu tich') ||
              t.contains('exp ky nang');
        });
        if (hasFloatingToast) {
          await Future<void>.delayed(const Duration(milliseconds: 750));
          final settled = await safeScan();
          if (isLibraryScreen(settled)) screen = settled;
        }
        quickTries++;
        final beforeTimers = screen.where(isTimer).length;
        final quick = quickBtns.first;
        if (!await gameGesture(quick.x, quick.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 550));
        final afterQuick = await _waitForScreen((items) =>
            isLibraryScreen(items) ||
            isSelectRetainerModal(items) ||
            _hasLabels(items, ['Xác nhận', 'Hủy']));
        if (afterQuick.isEmpty) return uncertain();
        if (isSelectRetainerModal(afterQuick)) {
          var modal = afterQuick;
          final titleItem = modal
              .where((i) => matchesText(i.text, 'chọn môn khách'))
              .firstOrNull ??
              modal
                  .where((i) => matchesText(i.text, 'thư viện'))
                  .firstOrNull;
          final maxR = modal.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = modal.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          final modalW = (titleItem != null && titleItem.x > 300
                  ? titleItem.x * 2
                  : (maxR > 540 ? maxR * 1.04 : 720.0))
              .clamp(720.0, 1440.0);
          final estH = maxY > 1200 ? maxY * 1.06 : 1610.0;
          final modalH =
              (estH > modalW * 2.16 ? estH : modalW * 2.16).clamp(1600.0, 3200.0);

          int parseSeatCap() {
            for (final src in [modal, screen]) {
              for (final item in src) {
                final m = RegExp(r'(?:cho da phai|cho hien tai)\s*:?\s*(\d+)\s*/\s*(\d+)')
                    .firstMatch(foldVietnamese(item.text));
                if (m != null) {
                  final used = int.tryParse(m.group(1) ?? '') ?? 0;
                  final total = int.tryParse(m.group(2) ?? '') ?? 0;
                  if (total > 0) {
                    return foldVietnamese(item.text).contains('cho hien tai')
                        ? (total - used).clamp(1, total)
                        : total;
                  }
                }
              }
            }
            return seatBtns.isNotEmpty ? seatBtns.length.clamp(1, 8) : 4;
          }

          int? parsePreselected(List<GameText> items) {
            for (final item in items) {
              final m = RegExp(r'cho da phai\s*:?\s*(\d+)\s*/\s*(\d+)')
                  .firstMatch(foldVietnamese(item.text));
              if (m != null) return int.tryParse(m.group(1) ?? '');
            }
            return null;
          }

          Future<bool> tapConfirmDispatch(List<GameText> cur) async {
            if (await tapRecognizedText(cur, 'Xác định phái')) return true;
            return gameGesture(modalW * 0.275, modalH * 0.853);
          }

          Future<void> tapCancelModal(List<GameText> cur) async {
            if (!await tapRecognizedText(cur, 'Hủy')) {
              await gameGesture(modalW * 0.725, modalH * 0.853);
            }
          }

          var dispatched = false;
          final preselected = parsePreselected(modal);
          if (preselected != null && preselected > 0) {
            if (await tapConfirmDispatch(modal)) {
              await Future<void>.delayed(const Duration(milliseconds: 550));
              final post = await _waitForScreen(
                (items) => isLibraryScreen(items) || isSelectRetainerModal(items),
                timeout: const Duration(seconds: 4),
              );
              if (isLibraryScreen(post)) {
                screen = post;
                dispatched = true;
              } else if (post.isNotEmpty) {
                modal = post;
              }
            }
          }

          if (!dispatched && !cancelled) {
            final needed = parseSeatCap();
            var checked = 0;
            final checkedRowKeys = <String>{};
            for (var page = 0; page < 8 && checked < needed && !cancelled; page++) {
              final checkboxX = modalW * 0.852;
              final expRows = modal
                  .where((i) =>
                      i.y > modalH * 0.25 &&
                      i.y < modalH * 0.80 &&
                      containsText(i.text, 'exp ky nang'))
                  .toList()
                ..sort((a, b) => a.y.compareTo(b.y));
              final rowAnchors = expRows.isNotEmpty
                  ? expRows
                  : (modal
                      .where((i) =>
                          i.y > modalH * 0.25 &&
                          i.y < modalH * 0.80 &&
                          RegExp(r'^cap\s*:\s*\d+').hasMatch(foldVietnamese(i.text)))
                      .toList()
                    ..sort((a, b) => a.y.compareTo(b.y)));

              final toTap = <({double y, String key})>[];
              for (final anchor in rowAnchors) {
                final y = expRows.isNotEmpty
                    ? anchor.y
                    : anchor.y + anchor.height * 1.6;
                // Identify the retainer card by its name above anchor.y (or its EXP line)
                // so scrolling to page 2 never re-taps & unchecks an overlapping row.
                final nameAbove = modal
                    .where((i) =>
                        i.y < anchor.y - 20 &&
                        anchor.y - i.y <= modalH * 0.08 &&
                        i.x < modalW * 0.70 &&
                        !foldVietnamese(i.text).startsWith('cap') &&
                        !foldVietnamese(i.text).startsWith('exp') &&
                        !foldVietnamese(i.text).startsWith('level') &&
                        !foldVietnamese(i.text).startsWith('hoc thuc') &&
                        foldVietnamese(i.text).length >= 4)
                    .toList()
                  ..sort((a, b) => b.y.compareTo(a.y));
                final rowKey = nameAbove.isNotEmpty
                    ? foldVietnamese(nameAbove.first.text)
                    : foldVietnamese(anchor.text);
                if (checkedRowKeys.contains(rowKey)) continue;
                if (toTap.every((prev) => (prev.y - y).abs() > modalH * 0.05)) {
                  toTap.add((y: y, key: rowKey));
                }
              }
              for (final row in toTap) {
                if (checked >= needed || cancelled) break;
                if (await gameGesture(checkboxX, row.y)) {
                  checked++;
                  checkedRowKeys.add(row.key);
                  await Future<void>.delayed(const Duration(milliseconds: 220));
                }
              }
              if (checked < needed && page < 7 && rowAnchors.length >= 3) {
                await gameGesture(
                  modalW * 0.50,
                  modalH * 0.72,
                  endX: modalW * 0.50,
                  endY: modalH * 0.34,
                  durationMs: 420,
                  holdAtEnd: true,
                );
                await Future<void>.delayed(const Duration(milliseconds: 450));
                final nextModal = await _waitForScreen(
                  isSelectRetainerModal,
                  timeout: const Duration(seconds: 3),
                );
                if (nextModal.isEmpty) break;
                modal = nextModal;
              } else {
                break;
              }
            }

            if (checked > 0 && await tapConfirmDispatch(modal)) {
              await Future<void>.delayed(const Duration(milliseconds: 650));
              final post = await _waitForScreen(
                (items) => isLibraryScreen(items) || isSelectRetainerModal(items),
                timeout: const Duration(seconds: 4),
              );
              if (isLibraryScreen(post)) {
                screen = post;
                dispatched = true;
              } else if (post.isNotEmpty) {
                modal = post;
              }
            }
          }

          if (!dispatched) {
            await tapCancelModal(modal);
            await Future<void>.delayed(const Duration(milliseconds: 550));
            screen = await _waitForScreen(isLibraryScreen);
          } else {
            count++;
            continue;
          }
        } else if (_hasLabels(afterQuick, ['Xác nhận', 'Hủy'])) {
          if (!await tapRecognizedText(afterQuick, 'Xác nhận')) return uncertain();
          await Future<void>.delayed(const Duration(milliseconds: 450));
          screen = await _waitForScreen(isLibraryScreen);
        } else {
          screen = afterQuick;
        }
        if (screen.isEmpty) return uncertain();
        final afterTimers = screen.where(isTimer).length;
        if (afterTimers > beforeTimers ||
            buttonsNamed({'chon mon khach', 'hoc tap', 'phai', 'phai di'}).length <
                seatBtns.length) {
          count++;
          continue;
        }
        // If Học tập nhanh tap was swallowed (e.g. by Thần tích banner) and empty seats
        // or Học tập nhanh are still on screen, re-loop to retry Học tập nhanh / fill seats!
        final stillEmptySeats = screen.any(
          (i) => containsText(i.text, 'phai mon khach di hoc'),
        );
        final stillHasQuick = screen.any((i) {
          final t = foldVietnamese(i.text);
          return t == 'hoc tap nhanh' || t == 'hoc lai' || t == 'hoc nhanh';
        });
        if (stillEmptySeats || (stillHasQuick && quickTries < 2)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
      }

      // 3. Assign an individual empty study slot via retainer picker, prioritizing
      //    retainers that were previously studying on this account.
      if (seatBtns.isNotEmpty) {
        final seat = seatBtns.first;
        if (!await gameGesture(seat.x, seat.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 450));
        bool isRetainerPicker(List<GameText> items) => items.any((i) {
              final t = foldVietnamese(i.text);
              return t == 'chon mon khach' ||
                  t == 'hoc tap' ||
                  t == 'phai' ||
                  t == 'chon' ||
                  t.contains('khong co mon khach') ||
                  t.contains('da het');
            });
        // Note: Chọn Môn Khách opens as a modal over Thư Viện, so the "Thư Viện"
        // top header often stays visible behind the dimmed backdrop; do NOT require !isLibraryScreen.
        var picker = await _waitForScreen(isRetainerPicker);
        if (picker.isEmpty) return uncertain();
        if (picker.any((i) {
          final t = foldVietnamese(i.text);
          return t.contains('khong co mon khach') || t.contains('da het');
        })) {
          await tapGameBack();
          screen = await _waitForScreen(isLibraryScreen);
          break;
        }

        List<GameText> rowButtonsOf(List<GameText> items) => items
            .where((i) {
              final t = foldVietnamese(i.text);
              return t == 'hoc tap' || t == 'phai' || t == 'chon';
            })
            .toList()
          ..sort((a, b) => a.y.compareTo(b.y));

        GameText? chosenBtn;
        String? chosenRetainer;
        final pendingPreferred = remembered
            .where((r) => !assignedThisRun.contains(foldVietnamese(r)))
            .toList();

        for (var swipeIdx = 0; swipeIdx < 4 && !cancelled; swipeIdx++) {
          final btns = rowButtonsOf(picker);
          if (pendingPreferred.isNotEmpty && btns.isNotEmpty) {
            for (final preferred in pendingPreferred) {
              final matchName = picker
                  .where((item) => matchesText(item.text, preferred))
                  .firstOrNull;
              if (matchName != null) {
                final rowBtn = btns.where((b) =>
                    (b.y - matchName.y).abs() <=
                    matchName.height * 2.8).firstOrNull;
                if (rowBtn != null) {
                  chosenBtn = rowBtn;
                  chosenRetainer = preferred;
                  break;
                }
              }
            }
          }
          if (chosenBtn != null || pendingPreferred.isEmpty || btns.length < 2) {
            break;
          }
          final topY = btns.first.y;
          final bottomY = btns.last.y;
          if (bottomY - topY < btns.first.height * 2) break;
          if (!await gameGesture(
            btns.first.x,
            bottomY,
            endX: btns.first.x,
            endY: topY,
            durationMs: 550,
            holdAtEnd: true,
          )) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 450));
          final nextPicker = await _waitForScreen(
            (items) => rowButtonsOf(items).isNotEmpty,
          );
          if (nextPicker.isEmpty) break;
          picker = nextPicker;
        }

        final pickBtn = rowButtonsOf(picker);
        final targetBtn = chosenBtn ?? (pickBtn.isNotEmpty ? pickBtn.first : null);
        ({double x, double y})? tapPoint = targetBtn != null
            ? (x: targetBtn.x, y: targetBtn.y)
            : null;
        if (tapPoint == null) {
          // On FHD+ screens ML Kit often misses golden "Phái" text on the gold gradient
          // button; tap the right-side button column aligned with the first retainer card.
          final title = picker
              .where((i) => matchesText(i.text, 'chọn môn khách'))
              .firstOrNull;
          final maxR = picker.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final modalW = (title != null && title.x > 300 ? title.x * 2 : maxR)
              .clamp(720.0, 1440.0);
          final anchors = picker
              .where((i) =>
                  (title == null || i.y > title.y + 150) &&
                  (RegExp(r'^cap\s*:\s*\d+').hasMatch(foldVietnamese(i.text)) ||
                      containsText(i.text, 'exp ky nang')))
              .toList()
            ..sort((a, b) => a.y.compareTo(b.y));
          if (anchors.isNotEmpty) {
            final a = anchors.first;
            tapPoint = (x: modalW * 0.822, y: a.y + a.height * 0.45);
          }
        }
        if (tapPoint == null || !await gameGesture(tapPoint.x, tapPoint.y)) {
          final title = picker
              .where((i) => matchesText(i.text, 'chọn môn khách'))
              .firstOrNull;
          if (title != null) {
            final maxR = picker.map((e) => e.right).reduce((a, b) => a > b ? a : b);
            final modalW = (title.x > 300 ? title.x * 2 : maxR).clamp(720.0, 1440.0);
            await gameGesture(modalW * 0.905, title.y);
          }
          return uncertain();
        }
        if (chosenRetainer != null) {
          assignedThisRun.add(foldVietnamese(chosenRetainer));
        }
        await Future<void>.delayed(const Duration(milliseconds: 450));
        screen = await _waitForScreen(
          (items) => isLibraryScreen(items) && !isRetainerPicker(items),
        );
        if (screen.isEmpty) return uncertain();
        count++;
        continue;
      }

      // No claimable or empty slots remain (all slots studying or full).
      break;
    }

    final finalHeader = screen
        .where((item) => matchesText(item.text, 'thư viện'))
        .firstOrNull;
    if (finalHeader != null) {
      captureRetainers(screen, finalHeader);
    }
    if (rememberedDirty && remembered.isNotEmpty && onRememberRetainers != null) {
      await onRememberRetainers(List<String>.unmodifiable(remembered));
    }

    final returned = openedFromCity
        ? await _returnFromCityTask(tapGameBack)
        : (await tapGameBack() &&
            await () async {
              final afterBack = await _waitForScreen(
                (items) => _isEstateHome(items) || isCityMap(items),
              );
              if (afterBack.isEmpty) return false;
              if (_isEstateHome(afterBack) || stayInCity) return true;
              return await tapRecognizedText(afterBack, 'Về Phủ') &&
                  (await _waitForScreen(_isEstateHome)).isNotEmpty;
            }());
    if (!returned) return uncertain();

    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  bool _isQuanPhuScreen(List<GameText> screen) =>
      screen.any((item) =>
          matchesText(item.text, 'Sứ Tiết Quan Phủ') ||
          matchesText(item.text, 'Sứ Tiết') ||
          matchesText(item.text, 'Quan Phủ') ||
          matchesText(item.text, 'Quan Viện') ||
          (matchesText(item.text, 'Thư Viện') &&
              !_hasLabels(screen, ['Về Phủ', 'Kinh Thành'])) ||
          matchesText(item.text, 'Thương Viện') ||
          matchesText(item.text, 'Thông tin cứ điểm') ||
          containsText(item.text, 'phủ hiện tại') ||
          containsText(item.text, 'lực hành động')) &&
      !_isEstateHome(screen);

  bool _hasQuanPhuSpendGuard(List<GameText> screen) {
    final maxY = screen.isEmpty
        ? 1610.0
        : screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final tickerFloorY = maxY > 1200 ? maxY * 0.88 : 1420.0;
    // Ignore the free "Ngài chưa mua Buff chiến đấu, có muốn tiếp tục cướp đoạt?" dialog.
    final isNoBuffPrompt = screen.any(
      (i) => containsText(i.text, 'chua mua buff chien dau'),
    );
    if (isNoBuffPrompt) return false;
    return screen.any((item) {
      // Ignore bottom world chat marquee (which contains "[府邸Tranh đoạt]").
      if (item.y >= tickerFloorY) return false;
      final t = foldVietnamese(item.text);
      return t.contains('nguyen bao') ||
          t.contains('knb') ||
          t.contains('tang toc') ||
          t.contains('mua luot') ||
          t.contains('bo sung luc hanh dong') ||
          t.contains('dan hanh quan');
    });
  }

  Future<List<GameText>> _openQuanPhuEnvoy() async {
    Future<List<GameText>> safeScan() => _waitForScreen(
      (items) => items.isNotEmpty,
      timeout: const Duration(seconds: 4),
    );
    var screen = await safeScan();
    if (_isQuanPhuScreen(screen)) return screen;
    if (!_isEstateHome(screen) &&
        (_hasLabels(screen, ['Về Phủ']) || _hasLabels(screen, ['Kinh Thành']))) {
      final tapped = await tapRecognizedText(screen, 'Về Phủ') ||
          await gameGesture(655, 115);
      if (tapped) {
        await Future<void>.delayed(const Duration(milliseconds: 550));
        screen = await _waitForScreen(_isEstateHome, timeout: const Duration(seconds: 4));
      }
    }

    if (_isEstateHome(screen)) {
      ({double x, double y})? findEnvoyPoint(List<GameText> items) {
        for (final target in const ['Sứ Tiết Quan Phủ', 'Sứ Tiết']) {
          final hits = _resolveLabelMatches(items, target);
          if (hits.isNotEmpty) {
            final h = hits.first;
            return (x: h.tapX, y: h.tapY - h.item.height * 2.2);
          }
        }
        final fuzzy = items.where((item) {
          if (item.y < 500 || item.y > 1400) return false;
          final f = foldVietnamese(item.text);
          return RegExp(r't[ij]et.*quan\s*ph|quan\s*ph[uv]|(?:su|si)\s*t[ij]et')
              .hasMatch(f);
        }).toList();
        if (fuzzy.isNotEmpty) {
          final h = fuzzy.first;
          return (x: h.x, y: h.y - h.height * 2.2);
        }
        // Sứ Tiết Quan Phủ stands right beside Trận Chí Tôn / Học Sĩ Đường on the left side.
        if (_hasLabels(items, ['Trận Chí Tôn']) ||
            _hasLabels(items, ['Học Sĩ Đường']) ||
            items.any((i) {
              final f = foldVietnamese(i.text);
              return f.contains('tran chi ton') ||
                  f.contains('tran ch') ||
                  f.contains('xh toi') ||
                  f.contains('tich diem') ||
                  f.contains('chi nguyen') ||
                  f.contains('hoc si duong') ||
                  f.contains('mat bao');
            })) {
          final maxR = items.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = items.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          final w = maxR > 540 ? maxR * 1.04 : 720.0;
          final h = maxY > 1200 ? maxY * 1.08 : 1610.0;
          return (x: w * 0.78, y: h * 0.60);
        }
        return null;
      }

      var pt = findEnvoyPoint(screen);
      if (pt == null) {
        final exit = screen
            .where((item) => matchesText(item.text, 'xuất phủ'))
            .firstOrNull;
        final footer = screen
            .where((item) => matchesText(item.text, 'phủ trạch'))
            .lastOrNull;
        final maxR = screen.isNotEmpty
            ? screen.map((e) => e.right).reduce((a, b) => a > b ? a : b)
            : 720.0;
        final maxY = screen.isNotEmpty
            ? screen.map((e) => e.y).reduce((a, b) => a > b ? a : b)
            : 1610.0;
        final screenW = exit != null && exit.right > 0
            ? exit.right * 1.02
            : (maxR > 540 ? maxR : 720.0);
        // Pan through the open middle courtyard (below the 2 rows of top event icons).
        final panY = exit != null && footer != null
            ? exit.y + (footer.y - exit.y) * 0.48
            : (maxY > 1200 ? maxY * 0.48 : 770.0);
      var prevPanSig = '';
      for (var i = 0; i < 3 && !cancelled; i++) {
        final curSig = screen
            .where((item) => item.y > 180 && item.y < 1300)
            .map((item) => foldVietnamese(item.text))
            .toList()
          ..sort();
        final sig = curSig.join('|');
        if (i > 0 && sig.isNotEmpty && sig == prevPanSig) break;
        prevPanSig = sig;
        if (!await gameGesture(
          screenW * 0.16,
          panY,
          endX: screenW * 0.86,
          endY: panY,
          durationMs: 360,
        )) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
        screen = await safeScan();
        if (_hasLabels(screen, ['Về Phủ', 'Kinh Thành'])) break;
        pt = findEnvoyPoint(screen);
        if (pt != null) break;
      }
      }

      if (pt != null && !_hasLabels(screen, ['Về Phủ', 'Kinh Thành'])) {
        final candidates = <({double x, double y})>[
          pt,
          (x: pt.x, y: pt.y + 70),
          (x: pt.x, y: pt.y - 50),
        ];
        bool isSettlementPopup(List<GameText> items) => items.any((i) {
              final f = foldVietnamese(i.text);
              return f.contains('cu diem da hoan thanh') ||
                  f.contains('tong tai nguyen nhan duoc');
            });
        for (final cand in candidates) {
          if (cancelled || !await gameGesture(cand.x, cand.y)) continue;
          final opened = await _waitForScreen(
            (items) => _isQuanPhuScreen(items) || isSettlementPopup(items),
            timeout: const Duration(seconds: 4),
          );
          if (opened.isEmpty) continue;
          if (isSettlementPopup(opened)) {
            // Dismiss stronghold settlement summary popup to enter Quan Phủ cleanly.
            final b = _quanPhuBounds(opened);
            await gameGesture(b.width * 0.50, b.height * 0.85);
            await Future<void>.delayed(const Duration(milliseconds: 550));
            final afterPopup = await _waitForScreen(
              _isQuanPhuScreen,
              timeout: const Duration(seconds: 4),
            );
            if (afterPopup.isNotEmpty) return afterPopup;
            continue;
          }
          return opened;
        }
      }
      // Sứ Tiết Quan Phủ lives inside Phủ Trạch, not Kinh Thành; do not wander out of Phủ Trạch.
      if (!_hasLabels(screen, ['Về Phủ', 'Kinh Thành'])) {
        return [];
      }
    }

    final opened = await _openCityTask(
      'Sứ Tiết Quan Phủ',
      aliases: const ['Sứ Tiết', 'Quan Phủ'],
    );
    if (!opened) return [];
    return _waitForScreen(_isQuanPhuScreen);
  }

  Future<bool> _returnFromQuanPhu(Future<bool> Function() tapGameBack) async {
    for (var step = 0; step < 4 && !cancelled; step++) {
      final before = await safeScan();
      if (_isEstateHome(before)) return true;
      if (_hasLabels(before, ['Về Phủ', 'Kinh Thành'])) {
        return await tapRecognizedText(before, 'Về Phủ') &&
            (await _waitForScreen(_isEstateHome)).isNotEmpty;
      }
      // Close "Thông tin cứ điểm" modal via its top-right red X BEFORE tapping
      // the background Quan Phủ dragon back button (never match the "Thông tin cứ điểm"
      // button on the main Sứ Tiết Quan Phủ screen!).
      final isInfoModal = !_hasLabels(before, ['Sứ Tiết Quan Phủ']) &&
          before.any((i) {
            final t = foldVietnamese(i.text);
            return t == 'thu thap' ||
                t == 'thu thap nhanh' ||
                t.contains('cua ta') ||
                t.contains('dang thu thap') ||
                t.contains('da ket toan') ||
                t.contains('chua co cu diem');
          });
      final infoPopup = isInfoModal
          ? before
              .where((i) => matchesText(i.text, 'Thông tin cứ điểm') && i.y < 700)
              .firstOrNull
          : null;
      if (infoPopup != null) {
        final b = _quanPhuBounds(before);
        await gameGesture(b.width * 0.905, infoPopup.y);
        await _waitForScreen(
          (items) => !items.any(
            (i) => matchesText(i.text, 'Thông tin cứ điểm') && i.y < 700,
          ) || _hasLabels(items, ['Sứ Tiết Quan Phủ']),
          timeout: const Duration(seconds: 3),
        );
        continue;
      }
      final backed = await tapGameBack();
      if (!backed) {
        final afterFail = await safeScan();
        if (_isEstateHome(afterFail)) return true;
        return false;
      }
      final screen = await _waitForScreen(
        (items) =>
            _isEstateHome(items) ||
            _hasLabels(items, ['Về Phủ', 'Kinh Thành']),
        timeout: const Duration(seconds: 4),
      );
      if (_isEstateHome(screen)) return true;
      if (_hasLabels(screen, ['Về Phủ', 'Kinh Thành'])) {
        return await tapRecognizedText(screen, 'Về Phủ') &&
            (await _waitForScreen(_isEstateHome)).isNotEmpty;
      }
    }
    return _isEstateHome(await safeScan());
  }

  Future<bool> _dismissQuanPhuReward(List<GameText> screen) async {
    if (!screen.any((item) {
      final t = foldVietnamese(item.text);
      return t.contains('nhan duoc') ||
          t.contains('chuc mung') ||
          t.contains('thuong');
    })) {
      return false;
    }
    final maxX = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    return gameGesture((maxX * 0.5).clamp(200.0, 540.0), maxY * 0.78);
  }

  Future<TaskExecution> collectQuanPhuStrongholds({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);

    final envoy = await _openQuanPhuEnvoy();
    if (envoy.isEmpty) return uncertain();

    final infoBtns = envoy.where((item) {
      final f = foldVietnamese(item.text);
      return matchesText(item.text, 'Thông tin cứ điểm') ||
          f.contains('thong tin cu diem') ||
          f.contains('cu diem') ||
          f.contains('cu dem') ||
          f.contains('thong tin cu') ||
          f.contains('thong tinuc');
    }).toList();
    ({double x, double y})? infoTap;
    if (infoBtns.isNotEmpty) {
      infoTap = (x: infoBtns.first.x, y: infoBtns.first.y);
    } else {
      // Bottom-left fallback beside Thương Viện when ML Kit garbles the 2-line icon label.
      final tv = envoy
          .where((i) =>
              matchesText(i.text, 'Thương Viện') ||
              containsText(i.text, 'thuong vie'))
          .firstOrNull;
      if (tv != null) {
        final b = _quanPhuBounds(envoy);
        infoTap = (x: b.width * 0.145, y: tv.y);
      }
    }
    if (infoTap == null || !await gameGesture(infoTap.x, infoTap.y)) {
      await _returnFromQuanPhu(tapGameBack);
      return uncertain();
    }

    bool isStrongholdList(List<GameText> items) =>
        items.any((i) =>
            matchesText(i.text, 'Thông tin cứ điểm') ||
            containsText(i.text, 'cứ điểm') ||
            matchesText(i.text, 'Thu thập') ||
            matchesText(i.text, 'Thu thập nhanh'));

    var listScreen = await _waitForScreen(isStrongholdList);
    if (listScreen.isEmpty) return uncertain();

    for (var step = 0; step < 10 && !cancelled; step++) {
      if (_hasQuanPhuSpendGuard(listScreen)) {
        if (_hasLabels(listScreen, ['Hủy'])) {
          await tapRecognizedText(listScreen, 'Hủy');
        }
        break;
      }
      final collectBtns = listScreen.where((item) {
        final t = foldVietnamese(item.text);
        return t == 'thu thap' || t == 'thu thap nhanh' || t == 'thu';
      }).toList()
        ..sort((a, b) => a.y.compareTo(b.y));

      if (collectBtns.isEmpty) break;
      final btn = collectBtns.first;
      if (!await gameGesture(btn.x, btn.y)) return uncertain();
      await Future<void>.delayed(const Duration(milliseconds: 550));

      final afterTap = await _waitForScreen((items) =>
          isStrongholdList(items) ||
          _hasQuanPhuSpendGuard(items) ||
          items.any((i) {
            final t = foldVietnamese(i.text);
            return t.contains('nhan duoc') || t.contains('chuc mung');
          }));
      if (afterTap.isEmpty) return uncertain();
      if (_hasQuanPhuSpendGuard(afterTap)) {
        if (_hasLabels(afterTap, ['Hủy'])) {
          await tapRecognizedText(afterTap, 'Hủy');
        }
        break;
      }
      if (await _dismissQuanPhuReward(afterTap)) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        listScreen = await _waitForScreen(isStrongholdList);
        if (listScreen.isEmpty) return uncertain();
      } else {
        listScreen = afterTap;
      }
      count++;
      if (foldVietnamese(btn.text) == 'thu thap nhanh') break;
    }

    // Close Thông tin cứ điểm popup (if still open) then return cleanly to Phủ Trạch.
    if (!await _returnFromQuanPhu(tapGameBack)) return uncertain();

    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  ({double width, double height}) _quanPhuBounds(List<GameText> items) {
    if (items.isEmpty) return (width: 720.0, height: 1610.0);
    final maxR = items.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = items.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final centerHeader = items.where((i) {
      final t = foldVietnamese(i.text);
      return i.y < 300 &&
          i.x > 300 &&
          (t == 'quan phu' ||
              t == 'quan vien' ||
              t == 'thu vien' ||
              t == 'thuong vien');
    }).firstOrNull;
    final headerW = centerHeader != null ? centerHeader.x * 2 : 0.0;
    final rawW = (maxR * 1.02) > headerW ? (maxR * 1.02) : headerW;
    return (
      width: rawW > 540 ? rawW.clamp(720.0, 1440.0) : 720.0,
      height: maxY > 1200 ? (maxY * 1.025).clamp(1600.0, 3200.0) : 1610.0,
    );
  }

  /// Opens the top-right tier dropdown in Quan Phủ / Quan / Thư / Thương and selects [tierLabel].
  Future<List<GameText>> _selectQuanPhuTier(
    List<GameText> currentScreen,
    String tierLabel,
  ) async {
    final b = _quanPhuBounds(currentScreen);
    for (final ddTap in [
      (x: b.width * 0.955, y: b.height * 0.178),
      (x: b.width * 0.84, y: b.height * 0.178),
    ]) {
      if (cancelled) return [];
      if (!await gameGesture(ddTap.x, ddTap.y)) continue;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final ddScreen = await _waitForScreen(
        (items) =>
            _hasLabels(items, ['Vượt qua số tầng']) ||
            items
                .where((i) =>
                    i.x >= b.width * 0.58 &&
                    i.y >= b.height * 0.18 &&
                    i.y <= b.height * 0.65 &&
                    RegExp(r'cap\s*[1-9]').hasMatch(foldVietnamese(i.text)))
                .length >=
                2,
        timeout: const Duration(seconds: 3),
      );
      if (ddScreen.isEmpty) continue;
      final b2 = _quanPhuBounds(ddScreen);
      final ddItems = ddScreen.where((item) {
        return item.x >= b2.width * 0.58 &&
            item.y >= b2.height * 0.18 &&
            item.y <= b2.height * 0.65;
      }).toList();
      var matches = ddItems
          .where((i) =>
              matchesText(i.text, tierLabel) || containsText(i.text, tierLabel))
          .toList();
      if (matches.isEmpty) {
        final foldedTier = foldVietnamese(tierLabel);
        final tierNum = RegExp(r'([1-9][0-9]*)$').firstMatch(foldedTier)?.group(1);
        matches = ddItems.where((i) {
          final f = foldVietnamese(i.text);
          if (foldedTier.contains('tu cam')) return f.contains('tu cam');
          return tierNum != null && RegExp('cap\\s*$tierNum\\b').hasMatch(f);
        }).toList();
      }
      debugPrint(
        '[TLQLG_QP] selectTier=$tierLabel ddItems=${ddItems.length} matches=${matches.length}'
        '${matches.isEmpty ? ' raw=${ddItems.map((e) => e.text).take(6).join("|")}' : ''}',
      );
      if (matches.isEmpty) {
        // Close dropdown safely on non-interactive title banner.
        await gameGesture(b2.width * 0.50, b2.height * 0.068);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        return [];
      }
      if (!await gameGesture(matches.first.x, matches.first.y)) return [];
      await Future<void>.delayed(const Duration(milliseconds: 950));
      return _waitForScreen(_isQuanPhuScreen, timeout: const Duration(seconds: 4));
    }
    return [];
  }

  /// Finds empty cells in the 4-column Quan Phủ / Institute grid using left-margin row numbers
  /// (with regular-grid fallback when ML Kit misses tiny margin digits) and absence of OCR
  /// player nameplates / timers in each cell.
  List<({int row, int col, double x, double y})> _findEmptyQuanPhuGridCells(
    List<GameText> screen, {
    required bool isFirstViewportAfterTierJump,
    required bool isInstitute,
  }) {
    final b = _quanPhuBounds(screen);
    final minRowY = isFirstViewportAfterTierJump
        ? b.height * 0.35
        : b.height * 0.23;
    final maxRowY = isInstitute ? b.height * 0.82 : b.height * 0.80;

    final rowMarkers = <({int row, double y})>[];
    for (final item in screen) {
      if (item.x > b.width * 0.10) continue;
      if (item.y < minRowY || item.y > maxRowY) continue;
      final n = int.tryParse(item.text.trim());
      if (n != null && n >= 2 && n <= 9999) {
        rowMarkers.add((row: n, y: item.y));
      }
    }
    rowMarkers.sort((a, b) => a.y.compareTo(b.y));

    // When ML Kit misses tiny grey margin row numbers (common on dark stone borders),
    // synthesize candidate rows along the fixed 4-column grid cadence (~0.094 * H per row).
    if (rowMarkers.isEmpty) {
      final fallbackFracs = isFirstViewportAfterTierJump
          ? const [0.45, 0.545, 0.64, 0.735]
          : const [0.30, 0.42, 0.54, 0.66, 0.76];
      for (var i = 0; i < fallbackFracs.length; i++) {
        rowMarkers.add((row: 100 + i, y: b.height * fallbackFracs[i]));
      }
    }

    final colFracs = isInstitute
        ? const [0.155, 0.382, 0.625, 0.855]
        : const [0.153, 0.368, 0.632, 0.854];

    final emptyCells = <({int row, int col, double x, double y})>[];
    for (final marker in rowMarkers) {
      for (var c = 0; c < colFracs.length; c++) {
        final cx = b.width * colFracs[c];
        final cy = marker.y;
        // Avoid tapping the floating "+" action button at bottom-right in institutes.
        if (isInstitute && c == 3 && cy > b.height * 0.78) continue;
        // Avoid tapping near the top-right dropdown box.
        if (c == 3 && cy < b.height * 0.25) continue;

        final hasOccupantText = screen.any((item) {
          if (item.x <= b.width * 0.10) return false; // left-margin row number
          if (matchesText(item.text, 'tlqlg')) return false;
          if (containsText(item.text, 'cấp ') && item.y < b.height * 0.24) {
            return false;
          }
          final dx = (item.x - cx).abs();
          final dy = item.y - cy;
          return dx <= b.width * 0.11 && dy >= -35 && dy <= 105;
        });
        if (!hasOccupantText) {
          emptyCells.add((row: marker.row, col: c + 1, x: cx, y: cy));
        }
      }
    }
    debugPrint('[TLQLG_QP] emptyCells=${emptyCells.length} markers=${rowMarkers.length} b=${b.width.round()}x${b.height.round()}');
    return emptyCells;
  }

  bool _isEmptyStrongholdModal(List<GameText> screen) => screen.any((i) {
        final f = foldVietnamese(i.text);
        return RegExp(r'khong\s*co\s*ai\s*chie[nm]\s*linh').hasMatch(f);
      });

  bool _isOccupiedStrongholdModal(List<GameText> screen) => screen.any((i) {
        final f = foldVietnamese(i.text);
        return RegExp(r'nguoi\s*chie[nm]\s*linh').hasMatch(f);
      });

  int? _extractRemainingPlunderCount(List<GameText> screen) {
    final pattern = RegExp(r'con\s*lai\s*:?\s*([0-9]+)\s*/\s*([0-9]+)');
    for (final item in screen) {
      final m = pattern.firstMatch(foldVietnamese(item.text));
      if (m != null) {
        return int.tryParse(m.group(1)!);
      }
    }
    return null;
  }

  ({int current, int cost})? _extractActionPointsCost(List<GameText> screen) {
    final pattern = RegExp(r'([0-9]+)\s*/\s*([0-9]+)');
    for (final item in screen) {
      final f = foldVietnamese(item.text);
      if (!f.contains('tieu hao') && !f.contains('luc hanh dong')) continue;
      final m = pattern.firstMatch(f);
      if (m != null) {
        final current = int.tryParse(m.group(1)!);
        final cost = int.tryParse(m.group(2)!);
        if (current != null && cost != null) {
          return (current: current, cost: cost);
        }
      }
    }
    return null;
  }

  Future<void> _closeStrongholdModal(List<GameText> modalScreen) async {
    final b = _quanPhuBounds(modalScreen);
    await gameGesture(b.width * 0.90, b.height * 0.196);
    await Future<void>.delayed(const Duration(milliseconds: 550));
  }

  Future<TaskExecution> sitQuanPhuEstate({
    required AccountProfile profile,
    required AutoSitPhuConfig config,
    required Future<bool> Function() tapGameBack,
  }) async {
    if (!config.matchesAccount(profile)) {
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);

    var envoy = await _openQuanPhuEnvoy();
    if (envoy.isEmpty) return uncertain();

    // Check top header: "Phủ hiện tại: Không có Phủ Đệ".
    // If the account already owns a Phủ Đệ, skip cleanly.
    final hasCurrentPhuHeader = envoy.any((i) => containsText(i.text, 'phủ hiện tại'));
    final hasNoPhu = envoy.any((i) => containsText(i.text, 'không có phủ đệ'));
    if (hasCurrentPhuHeader && !hasNoPhu) {
      await _returnFromQuanPhu(tapGameBack);
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }

    var grid = await _selectQuanPhuTier(envoy, config.level.label);
    if (grid.isEmpty) {
      await _returnFromQuanPhu(tapGameBack);
      return uncertain();
    }

    var prevSig = '';
    var exhaustedAttempts = false;
    for (var swipe = 0; swipe < 5 && !cancelled && count == 0 && !exhaustedAttempts; swipe++) {
      final cells = _findEmptyQuanPhuGridCells(
        grid,
        isFirstViewportAfterTierJump: swipe == 0,
        isInstitute: false,
      );
      for (final cell in cells) {
        if (cancelled) break;
        if (!await gameGesture(cell.x, cell.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 650));
        final modal = await _waitForScreen(
          (items) =>
              _isEmptyStrongholdModal(items) ||
              _isOccupiedStrongholdModal(items) ||
              _hasLabels(items, ['Cướp đoạt']),
          timeout: const Duration(seconds: 3),
        );
        if (modal.isEmpty) continue;

        final remPlunder = _extractRemainingPlunderCount(modal);
        if (remPlunder == 0) {
          exhaustedAttempts = true;
          await _closeStrongholdModal(modal);
          break;
        }
        // Strict safety: ONLY occupy truly empty houses ("Không có ai chiến lĩnh").
        if (!_isEmptyStrongholdModal(modal) || _isOccupiedStrongholdModal(modal)) {
          await _closeStrongholdModal(modal);
          continue;
        }
        if (!await tapRecognizedText(modal, 'Cướp đoạt')) {
          await _closeStrongholdModal(modal);
          continue;
        }
        await Future<void>.delayed(const Duration(milliseconds: 800));
        final afterTap = await _waitForScreen(
          (items) =>
              _hasLabels(items, ['Xác nhận', 'Hủy']) ||
              _isOccupiedStrongholdModal(items) ||
              _isQuanPhuScreen(items),
          timeout: const Duration(seconds: 4),
        );
        if (_hasLabels(afterTap, ['Xác nhận', 'Hủy']) &&
            !_hasQuanPhuSpendGuard(afterTap)) {
          await tapRecognizedText(afterTap, 'Xác nhận');
          await Future<void>.delayed(const Duration(milliseconds: 900));
        } else if (_hasQuanPhuSpendGuard(afterTap)) {
          if (_hasLabels(afterTap, ['Hủy'])) {
            await tapRecognizedText(afterTap, 'Hủy');
          }
          exhaustedAttempts = true;
          break;
        }
        final settled = await _waitForScreen(
          (items) => _isOccupiedStrongholdModal(items) || _isQuanPhuScreen(items),
          timeout: const Duration(seconds: 4),
        );
        final nowOwned = _isOccupiedStrongholdModal(settled) ||
            (settled.any((i) => containsText(i.text, 'phủ hiện tại')) &&
                !settled.any((i) => containsText(i.text, 'không có phủ đệ')));
        if (_isOccupiedStrongholdModal(settled) ||
            settled.any((i) => containsText(i.text, 'hiệu quả phủ'))) {
          await _closeStrongholdModal(settled);
        }
        if (nowOwned) {
          count = 1;
          break;
        }
      }
      if (count > 0 || exhaustedAttempts || cancelled) break;

      final b = _quanPhuBounds(grid);
      final sigTokens = grid
          .where((i) => i.y >= b.height * 0.22 && i.y <= b.height * 0.82)
          .map((i) => '${foldVietnamese(i.text)}@${(i.y / 25).round()}')
          .toList()
        ..sort();
      final sig = sigTokens.join('|');
      if (swipe > 0 && sig.isNotEmpty && sig == prevSig) break;
      prevSig = sig;
      if (!await gameGesture(
        b.width * 0.50,
        b.height * 0.72,
        endX: b.width * 0.50,
        endY: b.height * 0.30,
        durationMs: 360,
        holdAtEnd: true,
      )) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      grid = await _waitForScreen(_isQuanPhuScreen, timeout: const Duration(seconds: 4));
      if (grid.isEmpty) break;
    }

    if (!await _returnFromQuanPhu(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Finds the seat locations of an enemy or ally across Quan Phủ / Quan / Thư / Thương.
  Future<String> findQuanPhuSeatLocation(
    String rawQuery, {
    void Function(String)? onProgress,
  }) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return 'Nhập tên acc cần tìm trong Quan Phủ.';
    final foldedQuery = foldVietnamese(trimmed);
    final compactQuery = _compactFold(trimmed);
    if (compactQuery.isEmpty) return 'Tên acc không hợp lệ.';

    bool matchesQuery(String candidate) {
      final f = foldVietnamese(candidate);
      if (f.contains(foldedQuery)) return true;
      return compactQuery.length >= 2 && _compactFold(candidate).contains(compactQuery);
    }

    var screen = await _waitForScreen(
      (items) => items.isNotEmpty,
      timeout: const Duration(seconds: 4),
    );
    if (cancelled) return 'Đã dừng tìm kiếm.';

    ({double width, double height}) boundsOf(List<GameText> items) {
      if (items.isEmpty) return (width: 720.0, height: 1610.0);
      final maxR = items.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final maxY = items.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      return (
        width: maxR > 540 ? maxR * 1.04 : 720.0,
        height: maxY > 1200 ? maxY * 1.08 : 1610.0,
      );
    }

    bool hasRootBranchTabs(List<GameText> items) {
      final b = boundsOf(items);
      return items.any(
        (i) =>
            i.y > b.height * 0.78 &&
            (matchesText(i.text, 'thương viện') ||
                matchesText(i.text, 'thư viện') ||
                matchesText(i.text, 'quan viện')),
      );
    }

    Future<List<GameText>> ensureRootQuanPhu(List<GameText> current) async {
      var cur = current;
      for (var back = 0; back < 2 && !hasRootBranchTabs(cur) && !cancelled; back++) {
        final b = boundsOf(cur);
        await gameGesture(b.width * 0.92, b.height * 0.068);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final refreshed = await _waitForScreen(
          _isQuanPhuScreen,
          timeout: const Duration(seconds: 4),
        );
        if (refreshed.isEmpty) break;
        cur = refreshed;
      }
      return cur;
    }

    if (!_isQuanPhuScreen(screen)) {
      onProgress?.call('Đang mở Sứ Tiết Quan Phủ...');
      screen = await _openQuanPhuEnvoy();
      if (screen.isEmpty) {
        return 'Không mở được Sứ Tiết Quan Phủ.';
      }
    } else {
      screen = await ensureRootQuanPhu(screen);
    }

    final foundByBranch = <String, Set<({int? row, int col, bool centerRow1})>>{};
    final foundOrder = <String>[];

    List<String> formatSummaryParts() {
      final parts = <String>[];
      for (final branch in foundOrder) {
        final seats = foundByBranch[branch];
        if (seats == null || seats.isEmpty) continue;
        final singles = <String>[];
        final rowsPresent = <int>{};
        final seatsByRow = <int, List<int>>{};
        for (final s in seats) {
          if (branch == 'Phủ' && s.centerRow1) {
            singles.add('Phủ dòng 1');
          } else if (s.row == null) {
            singles.add('$branch cột ${s.col}');
          } else {
            rowsPresent.add(s.row!);
            (seatsByRow[s.row!] ??= []).add(s.col);
          }
        }
        final sortedRows = rowsPresent.toList()..sort();
        var i = 0;
        while (i < sortedRows.length) {
          final start = sortedRows[i];
          var end = start;
          while (i + 1 < sortedRows.length && sortedRows[i + 1] == end + 1) {
            i++;
            end = sortedRows[i];
          }
          if (end - start >= 1) {
            parts.add('$branch dòng $start đến $end');
          } else {
            final cols = (seatsByRow[start]!..sort()).toSet().toList();
            for (final c in cols) {
              parts.add('$branch $start.$c');
            }
          }
          i++;
        }
        parts.addAll(singles);
      }
      return parts;
    }

    ({int? row, int col, bool centerRow1}) locateSeat(
      String shortBranch,
      List<GameText> items,
      GameText match,
      double width,
    ) {
      final floorNums = items.where((item) {
        if (item.x > width * 0.14) return false;
        final t = item.text.trim();
        final n = int.tryParse(t);
        return n != null && n >= 1 && n <= 9999;
      }).toList()
        ..sort((a, b) => (a.y - match.y).abs().compareTo((b.y - match.y).abs()));
      var row = floorNums.isNotEmpty ? int.parse(floorNums.first.text.trim()) : null;
      // Row 1 palace (Tử Cấm Thành) has its nameplate well above tiny margin label "2" when "1" is missed.
      if (shortBranch == 'Phủ' &&
          row == 2 &&
          floorNums.first.y - match.y > 120) {
        row = 1;
      }
      final frac = width > 0 ? (match.x / width) : 0.5;
      final col = frac < 0.275
          ? 1
          : (frac < 0.50 ? 2 : (frac < 0.725 ? 3 : 4));
      final centerRow1 = shortBranch == 'Phủ' && row == 1 && frac >= 0.34 && frac <= 0.66;
      return (row: row, col: col, centerRow1: centerRow1);
    }

    List<GameText> findCellHits(
      List<GameText> items,
      double width,
      double height,
    ) {
      final body = items.where((item) {
        if (item.y < height * 0.17 || item.y > height * 0.86) return false;
        if (matchesText(item.text, 'tlqlg')) return false;
        return true;
      }).toList();
      final hits = <GameText>[];
      final seenKeys = <String>{};
      for (var i = 0; i < body.length; i++) {
        final a = body[i];
        var matched = matchesQuery(a.text);
        if (!matched) {
          for (var j = 0; j < body.length; j++) {
            if (i == j) continue;
            final b = body[j];
            if ((b.x - a.x).abs() <= width * 0.12 &&
                b.y > a.y &&
                (b.y - a.y) <= a.height * 2.4) {
              final noHyphen = '${a.text.trim().replaceAll(RegExp(r'-\s*$'), '')}${b.text.trim()}';
              final spaced = '${a.text.trim()} ${b.text.trim()}';
              if (matchesQuery(noHyphen) || matchesQuery(spaced)) {
                matched = true;
                break;
              }
            }
          }
        }
        if (matched) {
          final key = '${a.x.round()}:${a.y.round()}';
          if (seenKeys.add(key)) hits.add(a);
        }
      }
      return hits;
    }

    Future<void> scanCurrentGrid(
      String shortBranch,
      String scanLabel, {
      int maxSwipes = 5,
    }) async {
      var prevSig = '';
      for (var swipe = 0; swipe <= maxSwipes && !cancelled; swipe++) {
        final items = await scan();
        if (items.isEmpty) break;
        final b = boundsOf(items);
        final bodyHits = findCellHits(items, b.width, b.height);

        var addedAny = false;
        for (final hit in bodyHits) {
          final seat = locateSeat(shortBranch, items, hit, b.width);
          final set = foundByBranch.putIfAbsent(shortBranch, () {
            foundOrder.add(shortBranch);
            return <({int? row, int col, bool centerRow1})>{};
          });
          if (set.add(seat)) addedAny = true;
        }
        if (addedAny) {
          onProgress?.call('$trimmed: ${formatSummaryParts().join(", ")}');
        }

        final sig = items
            .where((i) => i.y >= b.height * 0.25 && i.y <= b.height * 0.85)
            .map((i) => i.text)
            .take(12)
            .join('|');
        if (swipe > 0 && sig == prevSig) break;
        prevSig = sig;
        if (swipe < maxSwipes && !cancelled) {
          final cur = formatSummaryParts();
          onProgress?.call(
            cur.isEmpty
                ? 'Đang quét "$trimmed" ở $scanLabel (${swipe + 1}/$maxSwipes)...'
                : '$trimmed: ${cur.join(", ")} · Quét $scanLabel...',
          );
          if (!await gameGesture(
            b.width * 0.50,
            b.height * 0.72,
            endX: b.width * 0.50,
            endY: b.height * 0.30,
            durationMs: 360,
            holdAtEnd: true,
          )) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
    }

    Future<void> scanBranch(
      String shortBranch,
      String scanLabel,
      List<String> tiers, {
      int maxSwipesPerTier = 5,
    }) async {
      await scanCurrentGrid(shortBranch, scanLabel, maxSwipes: 3);
      if (cancelled || tiers.length <= 1) return;

      final probe = await scan();
      if (probe.isEmpty) return;
      final b = boundsOf(probe);
      for (final tier in tiers.skip(1)) {
        if (cancelled) break;
        if (!await gameGesture(b.width * 0.84, b.height * 0.178)) break;
        await Future<void>.delayed(const Duration(milliseconds: 450));
        final ddScreen = await scan();
        final ddItems = ddScreen.where((item) {
          return item.x >= b.width * 0.65 &&
              item.y >= b.height * 0.19 &&
              item.y <= b.height * 0.56;
        }).toList();
        final hasDropdown = _hasLabels(ddScreen, ['Vượt qua số tầng']) ||
            ddItems.where((i) => containsText(i.text, 'cấp ')).length >= 2;
        if (!hasDropdown) break;

        final match = ddItems.where((i) => matchesText(i.text, tier) || containsText(i.text, tier)).toList();
        if (match.isEmpty) {
          // Close dropdown safely by tapping non-interactive title banner (never [+] Lực hành động).
          await gameGesture(b.width * 0.50, b.height * 0.068);
          await Future<void>.delayed(const Duration(milliseconds: 350));
          continue;
        }
        onProgress?.call('Đang quét "$trimmed" ở $tier...');
        if (!await gameGesture(match.first.x, match.first.y)) break;
        await Future<void>.delayed(const Duration(milliseconds: 550));
        await scanCurrentGrid(shortBranch, tier, maxSwipes: maxSwipesPerTier);
      }
    }

    onProgress?.call('Đang tìm "$trimmed" ở Phủ...');
    await scanBranch(
      'Phủ',
      'Phủ Đệ',
      const [
        'Tử Cấm Thành',
        'Cung Điện',
        'Vương Phủ',
        'Phủ Đệ cấp 1',
        'Phủ Đệ cấp 2',
        'Phủ Đệ cấp 3',
        'Phủ Đệ cấp 4',
      ],
      maxSwipesPerTier: 5,
    );

    const branches = <({String shortName, String label, double fallbackX})>[
      (shortName: 'Quan', label: 'Quan Viện', fallbackX: 0.73),
      (shortName: 'Thư', label: 'Thư Viện', fallbackX: 0.54),
      (shortName: 'Thương', label: 'Thương Viện', fallbackX: 0.34),
    ];
    for (final branch in branches) {
      if (cancelled) break;
      final cur = formatSummaryParts();
      onProgress?.call(
        cur.isEmpty
            ? 'Đang tìm "$trimmed" ở ${branch.label}...'
            : '$trimmed: ${cur.join(", ")} · Quét ${branch.shortName}...',
      );
      final current = await scan();
      final b = boundsOf(current);
      final tabs = _resolveLabelMatches(current, branch.label)
          .where((m) => m.item.y > b.height * 0.78)
          .toList();
      final tapX = tabs.isNotEmpty ? tabs.first.tapX : b.width * branch.fallbackX;
      final tapY = tabs.isNotEmpty ? tabs.first.tapY : b.height * 0.88;
      if (!await gameGesture(tapX, tapY)) continue;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      final branchScreen = await _waitForScreen(
        _isQuanPhuScreen,
        timeout: const Duration(seconds: 4),
      );
      if (branchScreen.isNotEmpty) {
        await scanBranch(
          branch.shortName,
          branch.label,
          [
            'Thiên Đô Điện Các',
            '${branch.label} cấp 1',
            '${branch.label} cấp 2',
            '${branch.label} cấp 3',
            '${branch.label} cấp 4',
            '${branch.label} cấp 5',
            '${branch.label} cấp 6',
          ],
          maxSwipesPerTier: 5,
        );
        if (!cancelled) {
          final after = await _waitForScreen(
            _isQuanPhuScreen,
            timeout: const Duration(seconds: 2),
          );
          await ensureRootQuanPhu(after.isNotEmpty ? after : branchScreen);
        }
      }
    }

    final summary = formatSummaryParts();
    if (cancelled) {
      return summary.isEmpty
          ? 'Đã dừng tìm kiếm.'
          : 'Tạm dừng · $trimmed: ${summary.join(", ")}';
    }
    if (summary.isEmpty) {
      return 'Không tìm thấy "$trimmed" trong Phủ/Quan/Thư/Thương.';
    }
    return 'Vị trí $trimmed: ${summary.join(", ")}';
  }

  static const _nhatKyHalls = <int, List<String>>{
    9: ['Bộ Quân', 'Cửu'],
    8: ['Hổ Thương', 'Bát'],
    7: ['Kiện Nhuệ', 'Thất'],
    6: ['Trung Vệ Quân', 'Lục'],
    5: ['Cấm Vệ Quân', 'Ngũ'],
    4: ['Tứ'],
    3: ['Tam'],
    2: ['Nhị'],
    1: ['Nhất'],
  };

  int? _nhatKyRemainingAttempts(List<GameText> screen) {
    final pattern = RegExp(
      r'(?:so\s*mon\s*khach\s*xuat\s*chien|so\s*lan\s*mien\s*phi|mon\s*khach\s*xuat\s*chien)\s*:?\s*([0-9Oo]+)\s*[/|]\s*([0-9Oo]+)',
    );
    for (final item in screen) {
      final m = pattern.firstMatch(foldVietnamese(item.text));
      if (m != null) {
        final cur = _parseOcrInt(m.group(1)!);
        final max = _parseOcrInt(m.group(2)!);
        if (max > 0 && cur <= max) return cur;
      }
    }
    return null;
  }

  bool _hasNhatKySpendGuard(List<GameText> screen) => screen.any((item) {
        final t = foldVietnamese(item.text);
        return t.contains('nguyen bao') ||
            t.contains('knb') ||
            t.contains('mua luot') ||
            t.contains('mua them') ||
            t.contains('tang toc');
      });

  /// Automates daily free challenges in Phụ Bản -> Nhất Kỵ Đương Thiên without spending KNB.
  Future<TaskExecution> runNhatKyDuongThien({
    required NhatKyConfig config,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    Future<TaskExecution> exitUncertain() async {
      await _returnFromFuBan(tapGameBack);
      return uncertain();
    }

    if (!await _openFuBanTab()) return uncertain();
    await Future<void>.delayed(const Duration(milliseconds: 550));

    var phuBan = await safeScan();
    if (phuBan.isEmpty) return exitUncertain();

    ({double w, double h}) dimsOf(List<GameText> items) {
      if (items.isEmpty) return (w: 720.0, h: 1600.0);
      final maxR = items.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final maxY = items.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      final w = maxR > 500 ? maxR : 720.0;
      final h = maxY > 900 ? maxY * 1.04 : 1600.0;
      return (w: w, h: h);
    }

    for (var scroll = 0; scroll < 3 && !cancelled; scroll++) {
      final d = dimsOf(phuBan);
      final nkHits = _resolveLabelMatches(phuBan, 'Nhất Kỵ Đương Thiên');
      if (nkHits.isNotEmpty && nkHits.first.item.y < d.h * 0.84) {
        final hit = nkHits.first;
        await gameGesture(hit.tapX, hit.tapY + hit.item.height * 2.5);
        await Future<void>.delayed(const Duration(milliseconds: 650));
        break;
      }
      await gameGesture(
        d.w * 0.50,
        d.h * 0.70,
        endX: d.w * 0.50,
        endY: d.h * 0.28,
        durationMs: 360,
        holdAtEnd: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 550));
      phuBan = await safeScan();
    }

    bool isNhatKyMap(List<GameText> items) =>
        _hasLabels(items, ['Nhất Kỵ Đương Thiên']) &&
        (items.any((i) => containsText(i.text, 'xuat chien')) ||
            _hasLabels(items, ['Bộ Quân']) ||
            _hasLabels(items, ['Chiến báo']));

    var map = await _waitForScreen(isNhatKyMap);
    if (map.isEmpty) return exitUncertain();

    final targetLevels = config.designatedHallLevel != null
        ? <int>[config.designatedHallLevel!]
        : (config.hallOrder == NhatKyOrder.strongToWeak
            ? <int>[1, 2, 3, 4, 5, 6, 7, 8, 9]
            : <int>[9, 8, 7, 6, 5, 4, 3, 2, 1]);

    for (var step = 0; step < 12 && !cancelled; step++) {
      final remaining = _nhatKyRemainingAttempts(map);
      if (remaining == 0) break;

      final d = dimsOf(map);
      GameText? hallHit;
      for (final lvl in targetLevels) {
        final aliases = _nhatKyHalls[lvl] ?? const <String>[];
        for (final name in aliases) {
          final m = _resolveLabelMatches(map, name);
          if (m.isNotEmpty) {
            hallHit = m.first.item;
            break;
          }
        }
        if (hallHit != null) break;
      }

      if (hallHit == null) {
        await gameGesture(
          d.w * 0.50,
          d.h * 0.30,
          endX: d.w * 0.50,
          endY: d.h * 0.70,
          durationMs: 360,
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
        map = await _waitForScreen(isNhatKyMap, timeout: const Duration(seconds: 4));
        if (map.isEmpty) return exitUncertain();
        continue;
      }

      if (!await gameGesture(hallHit.x, hallHit.y - hallHit.height * 2.0)) {
        return exitUncertain();
      }
      await Future<void>.delayed(const Duration(milliseconds: 550));

      final cityHall = await _waitForScreen((items) =>
          _hasLabels(items, ['Thông tin thành trì']) ||
          _hasLabels(items, ['Khiêu chiến']) ||
          _hasNhatKySpendGuard(items));
      if (cityHall.isEmpty) return exitUncertain();
      if (_hasNhatKySpendGuard(cityHall) && !_hasLabels(cityHall, ['Khiêu chiến'])) {
        if (_hasLabels(cityHall, ['Hủy'])) await tapRecognizedText(cityHall, 'Hủy');
        break;
      }
      if (!_hasLabels(cityHall, ['Khiêu chiến'])) {
        await tapGameBack();
        break;
      }

      if (!await tapRecognizedText(cityHall, 'Khiêu chiến')) return exitUncertain();
      await Future<void>.delayed(const Duration(milliseconds: 550));

      final postChallenge = await _waitForScreen((items) =>
          _hasNhatKySpendGuard(items) ||
          isNhatKyMap(items) ||
          _hasLabels(items, ['Xuất chiến']) ||
          _hasLabels(items, ['Tự động']) ||
          items.any((i) =>
              containsText(i.text, 'nhan duoc') ||
              containsText(i.text, 'chuc mung') ||
              containsText(i.text, 'chien thang') ||
              containsText(i.text, 'that bai')));
      if (postChallenge.isEmpty) return exitUncertain();

      if (_hasNhatKySpendGuard(postChallenge)) {
        if (_hasLabels(postChallenge, ['Hủy'])) {
          await tapRecognizedText(postChallenge, 'Hủy');
        } else {
          await tapGameBack();
        }
        break;
      }

      if (_hasLabels(postChallenge, ['Xuất chiến']) ||
          _hasLabels(postChallenge, ['Chọn Môn Khách'])) {
        if (config.designatedRetainer.isNotEmpty) {
          await tapRecognizedText(postChallenge, config.designatedRetainer);
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
        await tapRecognizedText(postChallenge, 'Xuất chiến');
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }

      final afterFight = await _waitForScreen(
        (items) =>
            isNhatKyMap(items) ||
            items.any((i) =>
                containsText(i.text, 'nhan duoc') ||
                containsText(i.text, 'chuc mung') ||
                containsText(i.text, 'ket thuc')),
        timeout: const Duration(seconds: 6),
      );
      if (afterFight.isNotEmpty && !isNhatKyMap(afterFight)) {
        final fd = dimsOf(afterFight);
        await gameGesture(fd.w * 0.50, fd.h * 0.75);
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
      count++;
      await tapGameBack();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      map = await _waitForScreen(isNhatKyMap, timeout: const Duration(seconds: 4));
      if (map.isEmpty) break;
    }

    if (!await _returnFromFuBan(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  Future<TaskExecution> sitQuanPhuInstitutes({
    required AccountProfile profile,
    required AutoSitInstitutesConfig config,
    required Future<bool> Function() tapGameBack,
  }) async {
    final matchingBranches = [
      for (final branch in InstituteBranch.values)
        if (config.forBranch(branch).matchesAccount(profile))
          (branch: branch, config: config.forBranch(branch)),
    ];
    if (matchingBranches.isEmpty) {
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }

    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);

    var envoy = await _openQuanPhuEnvoy();
    if (envoy.isEmpty) return uncertain();

    double fallbackBranchX(InstituteBranch branch) => switch (branch) {
          InstituteBranch.thuong => 0.34,
          InstituteBranch.thu => 0.54,
          InstituteBranch.quan => 0.73,
        };

    for (final entry in matchingBranches) {
      if (cancelled) return uncertain();
      final branch = entry.branch;
      final b = _quanPhuBounds(envoy);
      final tabs = _resolveLabelMatches(envoy, branch.buildingPrefix)
          .where((m) => m.item.y > b.height * 0.78)
          .toList();
      final tapX =
          tabs.isNotEmpty ? tabs.first.tapX : b.width * fallbackBranchX(branch);
      final tapY = tabs.isNotEmpty ? tabs.first.tapY : b.height * 0.88;
      debugPrint('[TLQLG_QP] opening branch=${branch.buildingPrefix} tap=($tapX,$tapY)');
      if (!await gameGesture(tapX, tapY)) return uncertain();

      // Crane sliding-door transition into Quan/Thư/Thương Viện takes ~1.5-2.5s.
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      final branchScreen = await _waitForScreen(
        (items) =>
            _isQuanPhuScreen(items) &&
            items.any((i) =>
                i.y < b.height * 0.15 &&
                (matchesText(i.text, branch.buildingPrefix) ||
                    containsText(i.text, branch.buildingPrefix))),
        timeout: const Duration(seconds: 7),
      );
      debugPrint('[TLQLG_QP] branchScreen=${branchScreen.length}');
      if (branchScreen.isEmpty) continue;

      final tierLabel = entry.config.level.labelFor(branch);
      var grid = await _selectQuanPhuTier(branchScreen, tierLabel);
      if (grid.isEmpty) {
        final bb = _quanPhuBounds(branchScreen);
        await gameGesture(bb.width * 0.92, bb.height * 0.068);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        envoy = await _waitForScreen(_isQuanPhuScreen,
            timeout: const Duration(seconds: 4));
        continue;
      }

      var branchSeated = false;
      var exhausted = false;
      var prevSig = '';
      for (var swipe = 0;
          swipe < 5 && !cancelled && !branchSeated && !exhausted;
          swipe++) {
        final cells = _findEmptyQuanPhuGridCells(
          grid,
          isFirstViewportAfterTierJump: swipe == 0,
          isInstitute: true,
        );
        for (final cell in cells) {
          if (cancelled) break;
          if (!await gameGesture(cell.x, cell.y)) return uncertain();
          await Future<void>.delayed(const Duration(milliseconds: 650));
          final modal = await _waitForScreen(
            (items) =>
                _isEmptyStrongholdModal(items) ||
                _isOccupiedStrongholdModal(items) ||
                _hasLabels(items, ['Cướp đoạt']),
            timeout: const Duration(seconds: 3),
          );
          if (modal.isEmpty) continue;

          final ap = _extractActionPointsCost(modal);
          if (ap != null && ap.current < ap.cost) {
            exhausted = true;
            await _closeStrongholdModal(modal);
            break;
          }
          // Strict safety: ONLY occupy truly empty desks ("Không có ai chiến lĩnh").
          if (!_isEmptyStrongholdModal(modal) ||
              _isOccupiedStrongholdModal(modal)) {
            await _closeStrongholdModal(modal);
            continue;
          }
          if (!await tapRecognizedText(modal, 'Cướp đoạt')) {
            await _closeStrongholdModal(modal);
            continue;
          }
          await Future<void>.delayed(const Duration(milliseconds: 700));
          final dispatch = await _waitForScreen(
            (items) =>
                _hasLabels(items, ['Phái của tôi']) ||
                _hasLabels(items, ['Xác nhận phái']) ||
                items.any((i) => matchesText(i.text, 'Phái')),
            timeout: const Duration(seconds: 4),
          );
          if (dispatch.isEmpty) {
            await _closeStrongholdModal(modal);
            continue;
          }
          // Check if 0 retainers available ("Môn khách có thể phái: 0/...").
          final zeroRetainers = dispatch.any((i) {
            final f = foldVietnamese(i.text);
            return f.contains('co the phai') &&
                RegExp(r':\s*0\s*/').hasMatch(f);
          });
          if (zeroRetainers) {
            if (_hasLabels(dispatch, ['Hủy'])) {
              await tapRecognizedText(dispatch, 'Hủy');
              await Future<void>.delayed(const Duration(milliseconds: 450));
            }
            exhausted = true;
            break;
          }

          // Pick up to configured number of retainers (default 1).
          final needRetainers = entry.config.retainersPerSeat.clamp(1, 5);
          var picked = 0;
          var curDispatch = dispatch;
          for (var p = 0; p < needRetainers && !cancelled; p++) {
            final phaiBtns = curDispatch
                .where((i) => matchesText(i.text, 'Phái'))
                .toList()
              ..sort((a, b) => a.y.compareTo(b.y));
            if (phaiBtns.isEmpty) break;
            if (!await gameGesture(phaiBtns.first.x, phaiBtns.first.y)) break;
            picked++;
            await Future<void>.delayed(const Duration(milliseconds: 450));
            if (p + 1 < needRetainers) {
              final nextDisp = await _waitForScreen(
                (items) => _hasLabels(items, ['Xác nhận phái']),
                timeout: const Duration(seconds: 2),
              );
              if (nextDisp.isNotEmpty) curDispatch = nextDisp;
            }
          }
          if (picked == 0) {
            if (_hasLabels(curDispatch, ['Hủy'])) {
              await tapRecognizedText(curDispatch, 'Hủy');
            }
            exhausted = true;
            break;
          }

          if (!await tapRecognizedText(curDispatch, 'Xác nhận phái')) {
            if (_hasLabels(curDispatch, ['Hủy'])) {
              await tapRecognizedText(curDispatch, 'Hủy');
            }
            continue;
          }
          await Future<void>.delayed(const Duration(milliseconds: 700));
          final confirm = await _waitForScreen(
            (items) =>
                items.any((i) => containsText(i.text, 'chua mua buff')) ||
                _hasLabels(items, ['Xác nhận', 'Hủy']) ||
                _isOccupiedStrongholdModal(items),
            timeout: const Duration(seconds: 4),
          );
          if (confirm.any((i) => containsText(i.text, 'chua mua buff')) ||
              (_hasLabels(confirm, ['Xác nhận', 'Hủy']) &&
                  !_hasQuanPhuSpendGuard(confirm))) {
            await tapRecognizedText(confirm, 'Xác nhận');
            await Future<void>.delayed(const Duration(milliseconds: 1100));
          } else if (_hasQuanPhuSpendGuard(confirm)) {
            if (_hasLabels(confirm, ['Hủy'])) {
              await tapRecognizedText(confirm, 'Hủy');
            }
            exhausted = true;
            break;
          }

          final settled = await _waitForScreen(
            (items) =>
                _isOccupiedStrongholdModal(items) ||
                items.any((i) => containsText(i.text, 'thời gian thu thập còn lại')) ||
                _isQuanPhuScreen(items),
            timeout: const Duration(seconds: 4),
          );
          final occupiedNow = _isOccupiedStrongholdModal(settled) &&
              !_hasLabels(settled, ['Cướp đoạt']);
          if (_isOccupiedStrongholdModal(settled) ||
              settled.any((i) => containsText(i.text, 'tài nguyên chờ thu thập'))) {
            await _closeStrongholdModal(settled);
          }
          if (occupiedNow) {
            branchSeated = true;
            count++;
            break;
          }
        }
        if (branchSeated || exhausted || cancelled) break;

        final gb = _quanPhuBounds(grid);
        final sigTokens = grid
            .where((i) => i.y >= gb.height * 0.22 && i.y <= gb.height * 0.82)
            .map((i) => '${foldVietnamese(i.text)}@${(i.y / 25).round()}')
            .toList()
          ..sort();
        final sig = sigTokens.join('|');
        if (swipe > 0 && sig.isNotEmpty && sig == prevSig) break;
        prevSig = sig;
        if (!await gameGesture(
          gb.width * 0.50,
          gb.height * 0.72,
          endX: gb.width * 0.50,
          endY: gb.height * 0.30,
          durationMs: 360,
          holdAtEnd: true,
        )) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
        grid = await _waitForScreen(_isQuanPhuScreen,
            timeout: const Duration(seconds: 4));
        if (grid.isEmpty) break;
      }

      // Return from Quan/Thư/Thương Viện back to root Quan Phủ before next branch.
      if (!cancelled) {
        final gb = _quanPhuBounds(grid.isNotEmpty ? grid : branchScreen);
        await gameGesture(gb.width * 0.92, gb.height * 0.068);
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        final rootBack = await _waitForScreen(
          (items) =>
              _isQuanPhuScreen(items) &&
              items.any((i) =>
                  i.y > gb.height * 0.78 &&
                  (matchesText(i.text, 'thương viện') ||
                      matchesText(i.text, 'quan viện'))),
          timeout: const Duration(seconds: 4),
        );
        if (rootBack.isNotEmpty) envoy = rootBack;
      }
    }

    if (!await _returnFromQuanPhu(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  Future<bool> _openCityTask(
    String task, {
    List<String> aliases = const [],
  }) async {
    Future<List<GameText>> safeScan() => _waitForScreen(
      (items) => items.isNotEmpty,
      timeout: const Duration(seconds: 4),
    );
    var city = await safeScan();
    if (_isEstateHome(city)) {
      var switched = await tapRecognizedText(city, 'Xuất Phủ') ||
          await tapRecognizedText(city, 'Kinh Thành');
      if (!switched && city.isNotEmpty) {
        // Fallback when OCR drops ornate gold "Xuất Phủ" and bottom "Kinh Thành" on Phủ Trạch.
        final maxR = city.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final maxY = city.map((e) => e.y).reduce((a, b) => a > b ? a : b);
        final estH = maxY > 900 ? maxY * 1.04 : 1600.0;
        final estW = maxR > 950
            ? maxR
            : (estH > 1900 ? 1080.0 : (maxR > 500 ? maxR : 720.0));
        switched = await gameGesture(estW * 0.923, estH * 0.086);
      }
      if (!switched) return false;
      city = await _waitForLabels(['Về Phủ', 'Kinh Thành']);
    }
    if (!_hasLabels(city, ['Về Phủ', 'Kinh Thành'])) return false;

    final targets = [task, ...aliases];
    ({GameText item, double tapX, double tapY})? findBuilding(
      List<GameText> screen,
    ) {
      if (screen.isEmpty) return null;
      final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;
      bool inMapBand(GameText item) =>
          item.y >= screenH * 0.11 && item.y <= screenH * 0.85;

      for (final target in targets) {
        final hits = _resolveLabelMatches(screen, target)
            .where((h) => inMapBand(h.item))
            .toList();
        if (hits.length == 1) return hits.single;
        if (hits.isNotEmpty) {
          hits.sort((a, b) => a.item.y.compareTo(b.item.y));
          return hits.first;
        }
      }

      // Join vertically stacked wooden plaques in Kinh Thành (e.g. "Binh" + "Khố",
      // "Thảo" + "Phạt", "Tàng" + "Kinh" + "Các") that ML Kit splits into separate lines.
      final mapItems = screen.where(inMapBand).toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      final maxDx = (screenH * 0.045).clamp(48.0, 95.0);
      final maxDy = (screenH * 0.068).clamp(65.0, 140.0);
      for (var i = 0; i < mapItems.length; i++) {
        final a = mapItems[i];
        final aFold = foldVietnamese(a.text);
        if (aFold.isEmpty) continue;
        final chain = <GameText>[a];
        var last = a;
        for (var j = i + 1; j < mapItems.length && chain.length < 4; j++) {
          final b = mapItems[j];
          final dy = b.y - last.y;
          if (dy > maxDy) break;
          if (dy > 4 && (b.x - a.x).abs() <= maxDx) {
            chain.add(b);
            last = b;
            final joined = chain.map((e) => e.text.trim()).join(' ');
            for (final target in targets) {
              if (matchesText(joined, target) || containsText(joined, target)) {
                final avgX =
                    chain.map((e) => e.x).reduce((x, y) => x + y) / chain.length;
                final avgY =
                    chain.map((e) => e.y).reduce((x, y) => x + y) / chain.length;
                return (item: a, tapX: avgX, tapY: avgY);
              }
            }
          }
        }
      }

      // Fallback: Lưu Đày's red notification dot often obscures "Lưu", leaving "Đày"/"tDay"/"Dag"/"uay"
      // right above Thông Thương in the mid-right Kinh Thành viewport.
      if (foldVietnamese(task) == 'luu day') {
        final partial = screen.where((item) {
          if (item.y < screenH * 0.36 || item.y > screenH * 0.48) return false;
          final f = foldVietnamese(item.text);
          return f == 'day' ||
              f == 'dag' ||
              f == 'uay' ||
              f == 'luu' ||
              f == 'tday' ||
              f == 'utday';
        }).firstOrNull;
        if (partial != null) {
          return (item: partial, tapX: partial.x, tapY: partial.y);
        }
        // Geometric anchor from Thông Thương (Lưu Đày sits directly up-left of Thông Thương).
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final screenW = maxR > 950
            ? maxR
            : (screenH > 1900 ? 1080.0 : (maxR > 500 ? maxR : 720.0));
        final tradeHits = _resolveLabelMatches(screen, 'Thông Thương')
            .where((h) => inMapBand(h.item) && h.tapX >= screenW * 0.28)
            .toList();
        if (tradeHits.isNotEmpty) {
          final t = tradeHits.first;
          final tapX = (t.tapX - screenW * 0.175).clamp(screenW * 0.10, screenW * 0.85);
          final tapY = (t.tapY - screenH * 0.073).clamp(screenH * 0.36, screenH * 0.46);
          return (item: t.item, tapX: tapX, tapY: tapY);
        }
      }
      // Fallback: Nhà Lao sits directly up-right of Liên Minh; ML Kit occasionally drops
      // its plaque over water while reading Liên Minh clearly (verified on 1080p Galaxy A50).
      if (foldVietnamese(task) == 'nha lao') {
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final screenW = maxR > 950
            ? maxR
            : (screenH > 1900 ? 1080.0 : (maxR > 500 ? maxR : 720.0));
        final lmHits = _resolveLabelMatches(screen, 'Liên minh')
            .where((h) => inMapBand(h.item) && h.tapX >= screenW * 0.12 && h.tapX <= screenW * 0.72)
            .toList();
        if (lmHits.isNotEmpty) {
          final lm = lmHits.first;
          final tapX = (lm.tapX + screenW * 0.195).clamp(screenW * 0.25, screenW * 0.90);
          final tapY = (lm.tapY - screenH * 0.078).clamp(screenH * 0.46, screenH * 0.56);
          return (item: lm.item, tapX: tapX, tapY: tapY);
        }
      }
      // Fallback: Tàng Kinh Các sits on the far-right misty island directly above/right of
      // Cục Bảo Vệ; ML Kit often drops its thin gold calligraphy over bright water while
      // reading Cục Bảo Vệ clearly. Use the verified geometric offset relative to Cục Bảo Vệ
      // (inviteLibraryTutor immediately verifies the opened "Tàng Kinh Các" screen).
      if (foldVietnamese(task) == 'tang kinh cac') {
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final screenW = maxR > 950
            ? maxR
            : (screenH > 1900 ? 1080.0 : (maxR > 500 ? maxR : 720.0));
        final cucPattern = RegExp(r'c[uv][ce]\s*b[ao][oesc]\s*[uv]e');
        final cuc = screen.where((item) {
          if (item.y < screenH * 0.55 || item.y > screenH * 0.85) return false;
          if (item.x < screenW * 0.30 || item.x > screenW * 0.80) return false;
          final f = foldVietnamese(item.text);
          return cucPattern.hasMatch(f) ||
              f.contains('cuc bao ve') ||
              f.contains('cue bae') ||
              f.contains('cue bac') ||
              f.contains('cue bao') ||
              f.contains('bao ve');
        }).firstOrNull;
        if (cuc != null) {
          final tapX = (cuc.x + screenW * 0.23).clamp(screenW * 0.68, screenW * 0.92);
          final tapY = (cuc.y - screenH * 0.24).clamp(screenH * 0.44, screenH * 0.55);
          return (item: cuc, tapX: tapX, tapY: tapY);
        }
      }
      // Fallback: Hoàng Cung sits directly above Thư Viện and right of Triều Hội / Nội Các
      // on the default CENTER Kinh Thành view; ML Kit frequently drops its ornate gold title.
      if (foldVietnamese(task) == 'hoang cung') {
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final screenW = maxR > 950
            ? maxR
            : (screenH > 1900 ? 1080.0 : (maxR > 500 ? maxR : 720.0));
        final libHits = _resolveLabelMatches(screen, 'Thư Viện')
            .where((h) => inMapBand(h.item))
            .toList();
        if (libHits.isNotEmpty) {
          final lib = libHits.first;
          final tapX = (lib.tapX + screenW * 0.08).clamp(screenW * 0.38, screenW * 0.78);
          final tapY = (lib.tapY - screenH * 0.14).clamp(screenH * 0.28, screenH * 0.44);
          return (item: lib.item, tapX: tapX, tapY: tapY);
        }
        final cabinetHits = screen.where((item) {
          if (!inMapBand(item)) return false;
          final f = foldVietnamese(item.text);
          return f.contains('noi cac') ||
              f.contains('n6icac') ||
              f.contains('ngicac') ||
              f.contains('trieu hoi') ||
              f.contains('trieu h6i');
        }).toList();
        if (cabinetHits.isNotEmpty) {
          final anc = cabinetHits.first;
          final tapX = (anc.x + screenW * 0.28).clamp(screenW * 0.45, screenW * 0.80);
          final tapY = (anc.y - screenH * 0.10).clamp(screenH * 0.28, screenH * 0.44);
          return (item: anc, tapX: tapX, tapY: tapY);
        }
      }
      // Fallback: relaxed contains match inside the playable city map band.
      for (final target in targets) {
        final folded = foldVietnamese(target);
        if (folded.length < 4) continue;
        final fuzzy = screen
            .where((item) =>
                inMapBand(item) && foldVietnamese(item.text).contains(folded))
            .toList();
        if (fuzzy.isNotEmpty) {
          final item = fuzzy.first;
          return (item: item, tapX: item.x, tapY: item.y);
        }
      }
      return null;
    }

    var hit = findBuilding(city);
    if (hit == null) {
      final backHeader = city
          .where((item) => matchesText(item.text, 'về phủ'))
          .firstOrNull;
      final bottomTab = city
          .where((item) => matchesText(item.text, 'kinh thành'))
          .lastOrNull;
      final maxR = city.isNotEmpty
          ? city.map((e) => e.right).reduce((a, b) => a > b ? a : b)
          : 720.0;
      final maxY = city.isNotEmpty
          ? city.map((e) => e.y).reduce((a, b) => a > b ? a : b)
          : 1600.0;
      final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;
      final rawW = backHeader?.right ?? maxR;
      final screenW = rawW > 950
          ? rawW
          : (screenH > 1900 ? 1080.0 : (rawW > 500 ? rawW : 720.0));
      final skyY = backHeader != null && bottomTab != null
          ? backHeader.y + (bottomTab.y - backHeader.y) * 0.30
          : screenH * 0.34;

      // Restrict viewport fingerprint strictly to the Kinh Thành building-plaque band
      // (y in 28%..80%): top HUD rows (Tòng Nhị Phẩm, Lương thực, KNB at y~15%) never move
      // during pans and would otherwise cause false viewportStuck aborts on 20:9 screens.
      Set<String> cityViewportSet(List<GameText> items) => items
          .where((i) =>
              i.y > screenH * 0.28 &&
              i.y < screenH * 0.80 &&
              i.x > screenW * 0.22)
          .map((i) => '${foldVietnamese(i.text)}@${(i.x / 75).round()}')
          .where((t) => t.length > 3)
          .toSet();

      final cucEdgePattern = RegExp(r'c[uv][ce]\s*b[ao][oesc]\s*[uv]e');
      bool atRightEdge(List<GameText> items) => items.any((i) {
            final f = foldVietnamese(i.text);
            return ((cucEdgePattern.hasMatch(f) ||
                        f.contains('cuc bao ve') ||
                        f.contains('cue bae') ||
                        f.contains('cue bac') ||
                        f.contains('cue bao')) &&
                    i.x <= screenW * 0.70 &&
                    i.y > screenH * 0.55) ||
                (f.contains('encac') && i.x < screenW * 0.20 && i.y > screenH * 0.55);
          });

      bool viewportStuck(Set<String> prev, Set<String> next) {
        if (prev.isEmpty || next.isEmpty) return false;
        final common = prev.intersection(next).length;
        final denom = prev.length > next.length ? prev.length : next.length;
        return denom > 0 && (common / denom) >= 0.72;
      }

      // Pan in gentle, calibrated steps (36% screen width, 420ms with holdAtEnd)
      // so momentum never overshoots mid-right buildings (Lưu Đày, Thông Thương, Nha Môn,
      // Liên Minh, Nhà Lao, Ngân Hiệu, Xếp Hạng), while viewportStuck stops cleanly at edges.
      Future<({GameText item, double tapX, double tapY})?> panSearch(
        int steps,
        bool panRight,
      ) async {
        final startX = screenW * (panRight ? 0.68 : 0.32);
        final endX = screenW * (panRight ? 0.32 : 0.68);
        var prevSet = cityViewportSet(city);
        var stuckStreak = 0;
        for (var i = 0; i < steps && !cancelled; i++) {
          if (!_hasLabels(city, ['Về Phủ', 'Kinh Thành'])) return null;
          if (!await gameGesture(
            startX,
            skyY,
            endX: endX,
            endY: skyY,
            durationMs: 420,
            holdAtEnd: true,
          )) {
            return null;
          }
          await Future<void>.delayed(const Duration(milliseconds: 280));
          city = await safeScan();
          final found = findBuilding(city);
          if (found != null) return found;
          final nextSet = cityViewportSet(city);
          if (panRight && atRightEdge(city)) {
            // Reached the far-right wall of Kinh Thành map.
            break;
          }
          if (viewportStuck(prevSet, nextSet)) {
            stuckStreak++;
            if (stuckStreak >= 2) break;
          } else {
            stuckStreak = 0;
          }
          prevSet = nextSet;
        }
        return null;
      }

      // Smart first pan direction verified from real 5-zone Kinh Thành panorama:
      // LEFT of center: Quán Trà Vui Vẻ, Diễn Võ, Hàn Lâm, Yến Tiệc, Quốc Gia, Thảo Phạt
      // CENTER (default entry): Triều Hội, Nội Các, Hoàng Cung, Thư Viện, Phủ Trạch, Binh Khố
      // MID-RIGHT: Lưu Đày, Thông Thương, Nha Môn, Liên Minh, Nhà Lao, Ngân Hiệu, Xếp Hạng
      // FAR-RIGHT: Thăm Hỏi, Tàng Kinh Các, Lăng Yên Các, Cục Bảo Vệ
      const rightSideKeywords = [
        'luu day',
        'thong thuong',
        'nha mon',
        'ngan hieu',
        'lien minh',
        'nha lao',
        'xep hang',
        'bang xep hang',
        'tham hoi',
        'tang kinh cac',
        'lang yen cac',
      ];
      final foldedTask = foldVietnamese(task);
      final preferRightFirst = rightSideKeywords.any(foldedTask.contains);

      // With stayInCity=true, the camera may start at the far-left or far-right wall
      // (e.g. Quán Trà Vui Vẻ or Cục Bảo Vệ). Sweep up to 8 steps so every mid-right
      // building is reachable; viewportStuck stops immediately on reaching either edge.
      hit = await panSearch(8, preferRightFirst) ??
          await panSearch(9, !preferRightFirst);
    }
    if (hit == null) return false;
    // If a matched building plaque sits clipped on the extreme left/right edge
    // (e.g. Lưu Đày "Đay@(32,990)"), pan gently inward once so its hitbox is clickable.
    final curMaxR = city.isNotEmpty
        ? city.map((e) => e.right).reduce((a, b) => a > b ? a : b)
        : 720.0;
    final curMaxY = city.isNotEmpty
        ? city.map((e) => e.y).reduce((a, b) => a > b ? a : b)
        : 1600.0;
    final curH = curMaxY > 900 ? curMaxY * 1.04 : 1600.0;
    final curW = curMaxR > 950
        ? curMaxR
        : (curH > 1900 ? 1080.0 : (curMaxR > 500 ? curMaxR : 720.0));
    if (hit.tapX < curW * 0.14 || hit.tapX > curW * 0.86) {
      final nearLeft = hit.tapX < curW * 0.14;
      final panStartX = curW * (nearLeft ? 0.36 : 0.64);
      final panEndX = curW * (nearLeft ? 0.62 : 0.38);
      if (await gameGesture(
        panStartX,
        curH * 0.34,
        endX: panEndX,
        endY: curH * 0.34,
        durationMs: 360,
        holdAtEnd: true,
      )) {
        await Future<void>.delayed(const Duration(milliseconds: 280));
        final centered = await safeScan();
        final refreshed = findBuilding(centered);
        if (refreshed != null) {
          hit = refreshed;
        } else {
          final shiftedX = (hit.tapX + (panEndX - panStartX))
              .clamp(curW * 0.12, curW * 0.88);
          hit = (item: hit.item, tapX: shiftedX, tapY: hit.tapY);
        }
      }
    }
    final isPalace = foldVietnamese(task) == 'hoang cung';
    final candidates = <({double x, double y})>[
      (x: hit.tapX, y: hit.tapY),
      if (isPalace)
        (
          x: (hit.tapX - hit.item.width * 1.15).clamp(20.0, hit.tapX),
          y: hit.tapY + hit.item.height * 1.6,
        ),
      (x: hit.tapX, y: hit.tapY + hit.item.height * 1.8),
      (x: hit.tapX + hit.item.height * 2.2, y: hit.tapY + hit.item.height * 2.8),
      (x: (hit.tapX - hit.item.height * 2.0).clamp(24.0, curW - 24.0), y: hit.tapY + hit.item.height * 2.4),
    ];
    for (final pt in candidates) {
      if (cancelled) return false;
      if (!await gameGesture(pt.x, pt.y)) continue;
      final leftCity = await _waitForScreen(
        (items) => !_hasLabels(items, ['Về Phủ', 'Kinh Thành']),
        timeout: const Duration(milliseconds: 3500),
      );
      if (leftCity.isNotEmpty) return true;
    }
    return false;
  }

  Future<bool> _returnFromCityTask(Future<bool> Function() tapGameBack) async {
    final initial = await safeScan();
    if (_isEstateHome(initial)) return true;
    var city = _hasLabels(initial, ['Về Phủ', 'Kinh Thành'])
        ? initial
        : <GameText>[];
    if (city.isEmpty) {
      for (var backTry = 0; backTry < 3 && !cancelled; backTry++) {
        if (!await tapGameBack()) return false;
        city = await _waitForScreen(
          (items) =>
              _hasLabels(items, ['Về Phủ', 'Kinh Thành']) || _isEstateHome(items),
          timeout: Duration(seconds: backTry == 0 ? 4 : 5),
        );
        if (city.isNotEmpty) break;
      }
    }
    if (city.isEmpty) return false;
    if (_isEstateHome(city)) return true;
    // When consecutive Kinh Thành tasks are queued, stay right inside Kinh Thành
    // instead of exiting to Phủ Trạch & re-entering (saves 2 transitions + camera reset per task).
    if (stayInCity) return true;
    return await tapRecognizedText(city, 'Về Phủ') &&
        (await _waitForScreen(_isEstateHome)).isNotEmpty;
  }

  Future<bool> selectSavedAccount(AccountProfile profile) async {
    final username = profile.username.trim();
    if (username.isEmpty ||
        username.contains('…') ||
        username.contains('...')) {
      return false;
    }

    List<GameText> rowTimes(List<GameText> items) => items
        .where(_isAccountRowTime)
        .toList()
      ..sort((a, b) => a.y.compareTo(b.y));

    ({double x, double top, double bottom})? swipe;
    String? previousViewport;
    var unchangedSwipes = 0;
    var scrollingDown = true;
    var reversedOnce = false;
    while (!cancelled) {
      final screen = await _waitForScreen((items) => rowTimes(items).isNotEmpty);
      final times = rowTimes(screen);
      if (times.isEmpty) {
        loginIssue = 'Không nhận diện được các hàng tài khoản đã lưu trong game.';
        return false;
      }
      final anchorLeft = 2 * times.first.x - times.first.right;
      final rowHeight = times.length >= 2
          ? (times.last.y - times.first.y) / (times.length - 1)
          : times.first.height * 4.5;
      final names = screen.where((item) {
        final f = foldVietnamese(item.text);
        if (_isAccountRowTime(item) ||
            _isAccountFormTitleText(item.text) ||
            matchesText(item.text, 'đăng nhập') ||
            f == 'login' ||
            f == 'log in' ||
            f == 'sign in' ||
            f == 'sign up') {
          return false;
        }
        final hasTimeBelow = times.any((time) {
          final gap = time.y - item.y;
          final left = 2 * item.x - item.right;
          final timeLeft = 2 * time.x - time.right;
          return gap > 0 && gap <= 3.2 * item.height &&
              (timeLeft - left).abs() <= 2.5 * item.height;
        });
        if (hasTimeBelow) return true;
        // Also capture the bottom-most visible row when its timestamp is clipped.
        final left = 2 * item.x - item.right;
        return (left - anchorLeft).abs() <= 2.5 * item.height &&
            item.y > times.last.y &&
            item.y - times.last.y <= rowHeight * 0.9;
      }).toList();
      final rows = _matchUsernameItems(names, username);
      if (rows.length == 1) {
        loginIssue = 'Đã thấy đúng tài khoản nhưng chưa xác nhận được thao tác chạm.';
        return gameGesture(rows.single.x, rows.single.y);
      }
      if (rows.length > 1) {
        loginIssue = 'Có nhiều hàng tài khoản khớp. AUTO đã dừng ở danh sách.';
        return false;
      }
      // Refresh the swipe lane when OCR sees enough of the list. A partly
      // clipped frame can still confirm the list with a single timestamp.
      if (times.length >= 2 && times.last.y - times.first.y >= times.first.height) {
        if (times.length >= 3) {
          // When 3+ rows are visible, keep ~1 row of overlap to avoid skipping an entry.
          final targetTop =
              times.first.y + (times.last.y - times.first.y) * 0.35;
          swipe = (x: times.first.x, top: targetTop, bottom: times.last.y);
        } else if (names.length >= 3) {
          // Only extend swipe bottom to a visible 3rd row's username below times.last,
          // never past the visible dropdown container (which would tap outside and close it).
          final lastVisibleY = names
              .map((n) => n.y)
              .fold<double>(times.last.y, (a, b) => b > a ? b : a);
          swipe = (
            x: times.first.x,
            top: times.first.y,
            bottom: lastVisibleY,
          );
        } else {
          swipe = (x: times.first.x, top: times.first.y, bottom: times.last.y);
        }
      }
      if (swipe == null && times.length == 1) {
        final title = screen.where((item) =>
            _isAccountFormTitleText(item.text)).singleOrNull;
        if (title != null) {
          // Anchor the scroll inside the account list, left of the delete icons.
          final start = title.y + 1.44 * title.x;
          final end = title.y + 0.78 * title.x;
          final timestamp = times.single;
          final x = title.x * 0.74;
          final timeLeft = 2 * timestamp.x - timestamp.right;
          if (timestamp.y >= end - 2.5 * timestamp.height &&
              timestamp.y <= start + 2 * timestamp.height &&
              x > timeLeft && x < 1.2 * title.x) {
            swipe = (x: x, top: end, bottom: start);
          }
        }
      }
      if (swipe == null) {
        loginIssue = 'Chưa xác định được vùng cuộn của danh sách tài khoản.';
        return false;
      }
      // Compare canonicalized visible usernames only so timestamp OCR accent
      // flicker ("đăng nhập" vs "đảng nhập") never blocks bottom-of-list detection.
      final sortedNames = [...names]..sort((a, b) => a.y.compareTo(b.y));
      final signature = sortedNames
          .map((item) => _canonicalAccount(item.text))
          .where((s) => s.isNotEmpty)
          .join('|');
      unchangedSwipes =
          (signature.isNotEmpty && signature == previousViewport)
              ? unchangedSwipes + 1
              : 0;
      previousViewport = signature;
      if (unchangedSwipes >= 2) {
        if (!reversedOnce) {
          // If the dropdown started mid-list or at the bottom, reverse and sweep upward once.
          scrollingDown = !scrollingDown;
          reversedOnce = true;
          unchangedSwipes = 0;
        } else {
          loginIssue = 'Danh sách không cuộn thêm. Chưa thấy hồ sơ đã chọn.';
          return false;
        }
      }
      final startY = scrollingDown ? swipe.bottom : swipe.top;
      final endY = scrollingDown ? swipe.top : swipe.bottom;
      if (!await gameGesture(
        swipe.x,
        startY,
        endX: swipe.x,
        endY: endY,
        durationMs: 220,
        holdAtEnd: true,
      )) {
        loginIssue = 'Không cuộn được danh sách tài khoản trong game.';
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return false;
  }

  Future<bool> selectServerAndEnter(
    AccountProfile profile, {
    Future<bool> Function()? tapGameBack,
  }) async {
    final entryServerCode = RegExp(
      r'^(?:vnm|vnn|vm|vn)\s*[-–—]?\s*s\s*([0-9]+)(?:\s+(?:doi|do|da|di|d[aoui]i?)\s*s(?:erv|ev|vr|e)?er)?$',
    );
    final listServerCode = RegExp(r'\b(?:vnm|vnn|vm|vn)\s*[-–—]?\s*s\s*([0-9]+)\b');
    bool matchesEntryServer(GameText item) =>
        entryServerCode.firstMatch(foldVietnamese(item.text))?.group(1) ==
        profile.server.toString();
    bool matchesListServer(GameText item) =>
        listServerCode.firstMatch(foldVietnamese(item.text))?.group(1) ==
        profile.server.toString();
    ({GameText enter, GameText? server, GameText? change})? entry(
      List<GameText> items,
    ) {
      if (_hasLabels(items, ['Danh sách Server'])) return null;
      final enter = items.where((item) => matchesText(item.text, 'vào game')).singleOrNull;
      if (enter == null) return null;
      bool onServerBar(GameText item) =>
          item.y < enter.y && enter.y - item.y <= 8 * enter.height &&
          (item.x - enter.x).abs() <= 9 * enter.height;
      final server = items.where((item) => onServerBar(item) &&
          entryServerCode.hasMatch(foldVietnamese(item.text))).singleOrNull;
      final change = items.where((item) => onServerBar(item) &&
          item.x > enter.x &&
          RegExp(r'^(?:doi|do|da|di|d[aoui]i?)\s*s(?:erv|ev|vr|e)?er$')
              .hasMatch(foldVietnamese(item.text))).singleOrNull;
      return server == null && change == null
          ? null
          : (enter: enter, server: server, change: change);
    }
    bool isEntryNotice(List<GameText> items) =>
        !_hasLabels(items, ['Danh sách Server']) &&
        (_hasLabels(items, ['Thông Báo', 'Xác nhận']) ||
            _isSessionReconnectDialog(items) ||
            _isNetworkRetryDialog(items) ||
            items.any((i) {
              final f = foldVietnamese(i.text);
              return RegExp(r'^thong\s*b[a-z]{1,3}$').hasMatch(f) ||
                  f == 'bao tri' ||
                  f.contains('tien hanh bao tri') ||
                  f.contains('thoi gian bao tri');
            }));
    bool isStuckOnPlayerInfo(List<GameText> items) =>
        _hasLabels(items, ['Thông tin người chơi']) &&
        !_isAccountForm(items) &&
        !_isSavedAccountList(items) &&
        !items.any((i) => containsText(i.text, 'đăng nhập thành công'));
    loginIssue = 'Chưa nhận diện được thanh server trên màn hình Vào Game.';
    var screen = await _waitForScreen(
      (items) =>
          entry(items) != null ||
          isEntryNotice(items) ||
          isStuckOnPlayerInfo(items),
    );
    if (isStuckOnPlayerInfo(screen) && !cancelled) {
      // When account switch happened from inside Thông tin người chơi, closing it
      // immediately drops to the Vào Game / Đổi Server screen.
      await Future<void>.delayed(const Duration(milliseconds: 650));
      var closed = false;
      if (tapGameBack != null) {
        closed = await tapGameBack();
      }
      if (!closed) {
        final h = screen
            .where((i) => matchesText(i.text, 'thông tin người chơi'))
            .firstOrNull;
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final width = maxR > 540 ? maxR * 1.02 : 720.0;
        await gameGesture(width * 0.94, h?.y ?? 160.0);
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      screen = await _waitForScreen(
        (items) => entry(items) != null || isEntryNotice(items),
      );
    }
    for (var i = 0; i < 3 && isEntryNotice(screen) && !cancelled; i++) {
      if (!await tapRecognizedText(screen, 'Xác nhận')) {
        // Maintenance / announcement banners (e.g. "ThongBáe / BẢO TRI") often dismiss
        // by tapping the bottom confirm/close button area around (50% W, 76% H).
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
        final w = maxR > 950 ? maxR : (maxY > 1900 ? 1080.0 : (maxR > 500 ? maxR : 720.0));
        final h = maxY > 900 ? maxY * 1.04 : 1600.0;
        await gameGesture(w * 0.50, h * 0.76);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      screen = await _waitForScreen(
        (items) => entry(items) != null || isEntryNotice(items),
      );
    }
    final current = entry(screen);
    if (current == null) return false;
    final server = current.server;
    if (server != null && matchesEntryServer(server)) {
      loginIssue = 'Server đã khớp nhưng thao tác Vào Game chưa được xác nhận.';
      return gameGesture(current.enter.x, current.enter.y);
    }
    loginIssue = 'Android chưa xác nhận thao tác chạm Đổi Server.';
    Future<bool> tapSwitchServer(
      ({GameText enter, GameText? server, GameText? change}) target,
    ) async {
      final change = target.change;
      if (change != null) return gameGesture(change.x, change.y);
      final srv = target.server;
      if (srv != null) {
        final x = target.enter.x + 1.75 * (target.enter.y - srv.y);
        return gameGesture(x, srv.y);
      }
      return false;
    }
    if (!await tapSwitchServer(current)) return false;

    bool isMyServerTab(GameText item) {
      final f = foldVietnamese(item.text);
      return f.contains('server cua toi') ||
          f.contains('erver cua toi') ||
          (f.contains('cua toi') && item.x < 420);
    }
    bool hasServerListDialog(List<GameText> items) =>
        _hasLabels(items, ['Danh sách Server']) &&
        (items.any(isMyServerTab) ||
            _hasLabels(items, ['Server đề cử']) ||
            _hasLabels(items, ['Nhiều hơn']));

    loginIssue = 'Đã chạm Đổi Server nhưng chưa nhận diện được danh sách server.';
    var tabs = <GameText>[];
    for (var retry = 0; retry < 3 && !cancelled; retry++) {
      tabs = await _waitForScreen(
        (items) => hasServerListDialog(items) || isEntryNotice(items),
        timeout: const Duration(seconds: 4),
      );
      if (tabs.isNotEmpty && isEntryNotice(tabs)) {
        if (!await tapRecognizedText(tabs, 'Xác nhận')) {
          final maxR = tabs.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = tabs.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          final w = maxR > 950 ? maxR : (maxY > 1900 ? 1080.0 : (maxR > 500 ? maxR : 720.0));
          final h = maxY > 900 ? maxY * 1.04 : 1600.0;
          await gameGesture(w * 0.50, h * 0.76);
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
        tabs = [];
      }
      if (hasServerListDialog(tabs)) break;
      final retryScreen = await safeScan();
      final stillEntry = entry(retryScreen);
      if (stillEntry != null) {
        await tapSwitchServer(stillEntry);
      }
    }
    if (!hasServerListDialog(tabs)) return false;
    loginIssue = 'Không mở được thẻ Server của tôi.';
    final myServerTab = tabs.where(isMyServerTab).firstOrNull;
    final openedMyServers = myServerTab != null
        ? await gameGesture(myServerTab.x, myServerTab.y)
        : await tapRecognizedText(tabs, 'Server của tôi');
    if (!openedMyServers) return false;

    loginIssue = 'Chưa thấy server của hồ sơ trong danh sách Server của tôi.';
    var list = await _waitForScreen(
      (items) => hasServerListDialog(items) && items.any(matchesListServer),
      timeout: const Duration(seconds: 4),
    );
    if (list.isEmpty && !cancelled) {
      // Scroll Server của tôi if the user has more servers than fit in one viewport.
      for (var scroll = 0; scroll < 5 && list.isEmpty && !cancelled; scroll++) {
        final cur = await _waitForScreen(
          hasServerListDialog,
          timeout: const Duration(seconds: 3),
        );
        if (cur.isEmpty) break;
        if (cur.any(matchesListServer)) {
          list = cur;
          break;
        }
        final header = _resolveLabelMatches(cur, 'Danh sách Server').firstOrNull?.item;
        final width = header != null ? header.x * 2 : 720.0;
        final topY = header != null ? header.y + width * 0.25 : 420.0;
        await gameGesture(
          width * 0.65,
          topY + width * 0.55,
          endX: width * 0.65,
          endY: topY,
          durationMs: 400,
          holdAtEnd: true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));
        list = await _waitForScreen(
          (items) => hasServerListDialog(items) && items.any(matchesListServer),
          timeout: const Duration(seconds: 2),
        );
      }
    }
    final rows = list.where(matchesListServer);
    if (cancelled || rows.length != 1) return false;

    final row = rows.single;
    final character = profile.character.trim();
    if (character.isNotEmpty) {
      final nameMatches = list.where((item) =>
          (matchesText(item.text, character) ||
              containsText(item.text, character)) &&
          item.x < row.x &&
          item.y >= row.y &&
          item.y - row.y <= 2 * row.height);
      if (nameMatches.length != 1) {
        loginIssue = 'Đã thấy server nhưng chưa xác nhận được nhân vật đi kèm.';
        return false;
      }
    }

    loginIssue = 'Chưa xác nhận được server sau khi chọn.';
    if (!await gameGesture(row.x, row.y)) return false;
    final verified = await _waitForScreen((items) {
      final server = entry(items)?.server;
      return server != null && matchesEntryServer(server);
    });
    final enter = entry(verified)?.enter;
    return enter != null && await gameGesture(enter.x, enter.y);
  }

  bool _hasLabels(
    List<GameText> screen,
    List<String> labels, {
    bool Function(String, String)? matches,
  }) {
    if (matches == null) {
      return labels.every((label) => _resolveLabelMatches(screen, label).isNotEmpty);
    }
    final recognized = screen.map((item) => normalize(item.text)).toSet();
    final folded = screen.map((item) => foldVietnamese(item.text)).toSet();
    return labels.every((label) {
      final target = normalize(label);
      final foldedTarget = foldVietnamese(label);
      return recognized.any((item) => matches(item, target)) ||
          folded.any((item) => matches(item, foldedTarget));
    });
  }

  Future<List<GameText>> _waitForLabels(
    List<String> labels, {
    bool Function(String, String)? matches,
  }) => _waitForScreen((screen) => _hasLabels(screen, labels, matches: matches));

  bool _isTouchProtectionOverlay(List<GameText> screen) {
    if (screen.isEmpty) return false;
    final hasSwipeLock = screen.any((i) {
      final f = foldVietnamese(i.text);
      return f.contains('keo bieu tuong khoa') || f.contains('keo de mo khoa');
    });
    if (hasSwipeLock) return true;
    final hasBrightness = screen.any((i) => containsText(i.text, 'do sang'));
    final hasTimeoutOrBattery = screen.any((i) {
      final f = foldVietnamese(i.text);
      return f.contains('thoi gian cho') || f.contains('pin con lai');
    });
    return hasBrightness && hasTimeoutOrBattery;
  }

  Future<List<GameText>> _waitForScreen(
    bool Function(List<GameText>) matches, {
    void Function(PlatformException)? onScanFailed,
    bool Function()? abortWait,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final timer = Stopwatch()..start();
    var limit = timeout;
    while (!cancelled && timer.elapsed < limit) {
      try {
        final screen = await scan();
        if (!cancelled && _isTouchProtectionOverlay(screen)) {
          final now = DateTime.now();
          if (_lastTouchUnlockAt == null ||
              now.difference(_lastTouchUnlockAt!).inMilliseconds >= 1500) {
            _lastTouchUnlockAt = now;
            final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
            final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
            final w = maxR > 500 ? maxR : 1080.0;
            final h = maxY > 900 ? maxY * 1.15 : 2340.0;
            debugPrint('[TLQLG] Unlocking Samsung Game Booster Touch Protection');
            await gameGesture(
              w * 0.5,
              h * 0.5,
              endX: w * 0.88,
              endY: h * 0.5,
              durationMs: 450,
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        if (!cancelled && matches(screen)) {
          return screen;
        }
        if (!cancelled && _isNetworkRetryDialog(screen)) {
          final now = DateTime.now();
          if (_lastNetworkRetryAt == null ||
              now.difference(_lastNetworkRetryAt!).inMilliseconds >= 1500) {
            _lastNetworkRetryAt = now;
            await tapRecognizedText(screen, 'Xác nhận');
          }
        }
        if (abortWait?.call() == true) return [];
      } on PlatformException catch (error) {
        if (error.code != 'SCAN_FAILED') rethrow;
        final detail = error.details;
        // Brief floating bubbles (e.g. Zalo ~30s) can steal focus temporarily.
        if (abortWait == null &&
            detail is String &&
            detail.startsWith('GAME_NOT_FOREGROUND') &&
            limit < const Duration(seconds: 35)) {
          limit = const Duration(seconds: 35);
        }
        onScanFailed?.call(error);
        if (abortWait?.call() == true) return [];
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return [];
  }

  Future<bool> recoverToEstate({
    required Future<bool> Function() tapGameBack,
    required Future<bool> Function() closeDialog,
    Future<bool> Function(GameText)? muteNotice,
  }) async {
    Future<List<GameText>> tryScan() async {
      try {
        return await scan();
      } on PlatformException catch (error) {
        if (error.code != 'SCAN_FAILED') rethrow;
        await openGame();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        return [];
      }
    }

    var lastExitSig = '';
    var lastModalTapSig = '';
    for (var attempt = 0; attempt < 10 && !cancelled; attempt++) {
      final screen = await tryScan();
      if (_isEstateHome(screen)) return true;
      if (_isReturnToServerDialog(screen) || _isExitGameDialog(screen)) {
        await tapRecognizedText(screen, 'Hủy');
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }
      if (_isVersionChangelog(screen) ||
          _isEstateNotice(screen) ||
          _isEstateReminder(screen) ||
          _isFortunePacket(screen) ||
          _isFortuneDisableConfirm(screen)) {
        final home = await _waitForEstate(
          initial: screen,
          muteNotice: muteNotice,
        );
        if (home.isNotEmpty) return true;
      }
      if (_isSessionReconnectDialog(screen) ||
          _isServerListDialog(screen) ||
          _accountSwitchOnEntry(screen) != null ||
          _isAccountPicker(screen) ||
          _isAccountForm(screen) ||
          _isSavedAccountList(screen)) {
        return false;
      }
      if (screen.any((i) => containsText(i.text, 'xem quang cao'))) {
        if (!await closeDialog()) {
          final exit = _resolveLabelMatches(screen, 'Xuất Phủ').firstOrNull?.item;
          final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          final width = exit != null && exit.right > 0
              ? exit.right * 1.02
              : (maxR > 480 ? maxR : 720.0);
          final height = maxY > 900 ? maxY * 1.04 : 1600.0;
          final adTitle = screen
              .where((i) => containsText(i.text, 'thuong xem quang cao'))
              .firstOrNull;
          final closeY = adTitle != null ? adTitle.y : height * 0.382;
          await gameGesture(width * 0.87, closeY);
        }
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }
      // "Chọn môn khách" has TWO variants in Thư Viện:
      // 1) Quick-study ("Học tập nhanh"): bottom buttons "Xác định phái" / "Hủy", NO top-right X.
      // 2) Individual-seat ("Hãy nhấp để phái..."): has top-right red X (~0.905*W, title.y) and NO Hủy.
      final isQuickRetainerModal = _hasLabels(screen, ['Xác định phái', 'Hủy']) ||
          screen.any((i) => foldVietnamese(i.text).startsWith('cho da phai')) ||
          (_hasLabels(screen, ['Chọn môn khách']) &&
              !screen.any((i) {
                final f = foldVietnamese(i.text);
                return f.contains('loi du tinh') ||
                    f.contains('thoi gian hoc') ||
                    f.contains('buff thoi trang');
              }));
      if (isQuickRetainerModal) {
        if (!await tapRecognizedText(screen, 'Hủy')) {
          final title = screen
              .where((i) => matchesText(i.text, 'chọn môn khách'))
              .firstOrNull;
          final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          final width = (title != null && title.x > 300
                  ? title.x * 2
                  : (maxR > 480 ? maxR : 720.0))
              .clamp(720.0, 1440.0);
          final estH = maxY > 1200 ? maxY * 1.06 : 1600.0;
          final height =
              (estH > width * 2.16 ? estH : width * 2.16).clamp(1600.0, 3200.0);
          await gameGesture(width * 0.725, height * 0.853);
        }
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }
      if (_hasLabels(screen, ['Chọn môn khách'])) {
        final title = screen
            .where((i) => matchesText(i.text, 'chọn môn khách'))
            .firstOrNull;
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final width = (title != null && title.x > 300
                ? title.x * 2
                : (maxR > 480 ? maxR : 720.0))
            .clamp(720.0, 1440.0);
        await gameGesture(width * 0.905, title?.y ?? 435.0);
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }
      // Nha môn proposal modal ("2.Bàn lại"): cancel cleanly to return to Nha môn hall.
      final cancelProposal = screen
          .where((i) => foldVietnamese(i.text).contains('ban lai'))
          .firstOrNull;
      if (cancelProposal != null) {
        await gameGesture(cancelProposal.x, cancelProposal.y);
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }
      // Nha môn / Diễn võ victory summary overlay ("Kết Thúc" + "Luận Chiến").
      final finishSummaryBtn = screen.where((i) {
        final f = foldVietnamese(i.text);
        return (f == 'ket thuc' || f == 'ket thuc luan chien') &&
            screen.any((o) =>
                containsText(o.text, 'luan chien') ||
                containsText(o.text, 'xet lai') ||
                containsText(o.text, 'diem so nha mon'));
      }).firstOrNull;
      if (finishSummaryBtn != null) {
        await gameGesture(finishSummaryBtn.x, finishSummaryBtn.y);
        await Future<void>.delayed(const Duration(milliseconds: 650));
        continue;
      }
      // Prioritize inner/frontmost modals (e.g. "Chi tiết" item card or "Nội dung thư")
      // before outer backdrop modals ("Chi tiết hoạt động", "Thư tín").
      final innerModalHeader = screen.where((i) {
        final t = foldVietnamese(i.text);
        return t == 'chi tiet' || t == 'noi dung thu';
      }).firstOrNull;
      final modalHeader = innerModalHeader ??
          screen.where((i) {
            final t = foldVietnamese(i.text);
            return t == 'thu tin' ||
                t == 'chi tiet hoat dong' ||
                t == 'chi tiet quy tac' ||
                t == 'thong tin tai khoan' ||
                (t == 'thong tin cu diem' && i.y < 700) ||
                t == 'chon tri ky';
          }).firstOrNull;
      if (modalHeader != null) {
        final modalSig = '${foldVietnamese(modalHeader.text)}@${modalHeader.y.round()}';
        if (modalSig == lastModalTapSig) {
          // Repeated top-right X tap had no effect; try Hủy / Đóng / visual close / back.
          if (_hasLabels(screen, ['Hủy'])) {
            await tapRecognizedText(screen, 'Hủy');
          } else if (_hasLabels(screen, ['Đóng'])) {
            await tapRecognizedText(screen, 'Đóng');
          } else if (!await closeDialog()) {
            await tapGameBack();
          }
          await Future<void>.delayed(const Duration(milliseconds: 550));
          continue;
        }
        lastModalTapSig = modalSig;
        final exit = _resolveLabelMatches(screen, 'Xuất Phủ').firstOrNull?.item;
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final headerW = modalHeader.x > 300 ? modalHeader.x * 2 : 0.0;
        final width = exit != null && exit.right > 0
            ? exit.right * 1.02
            : (headerW > maxR ? headerW : (maxR > 480 ? maxR : 720.0));
        await gameGesture(width * 0.905, modalHeader.y);
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }
      // Also detect "Chi tiết hoạt động" modal when OCR misses its banner title
      // (e.g. "Chủ đề HĐ:" + "Thưởng cá nhân" over Trận Chí Tôn).
      final detailBodyAnchor = screen.where((i) {
        final t = foldVietnamese(i.text);
        return t.startsWith('chu de hd') || t.contains('quy tac: chi tiet');
      }).firstOrNull;
      if (detailBodyAnchor != null) {
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final width = maxR > 540 ? maxR * 1.04 : 720.0;
        final closedVisually = await closeDialog();
        if (!closedVisually) {
          // Red X sits ~80px (0.075*width) above "Chủ đề HĐ:" on the right edge.
          await gameGesture(width * 0.905, (detailBodyAnchor.y - width * 0.075).clamp(120.0, detailBodyAnchor.y));
        }
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }
      if (_hasLabels(screen, ['Về Phủ'])) {
        await tapRecognizedText(screen, 'Về Phủ');
      } else if (_hasLabels(screen, ['Phủ Trạch', 'Kinh Thành', 'Phụ Bản'])) {
        // On bottom-tab screens (e.g. Phụ Bản / Cửa Tiệm / Ải / Môn Khách), tap Phủ Trạch tab directly.
        await tapRecognizedText(screen, 'Phủ Trạch');
      } else if (screen.any(_isSmithReward) ||
          screen.any((i) {
            final f = foldVietnamese(i.text);
            return f.contains('chuc mung nhan duoc') ||
                RegExp(r'^b[ao]ng\s*(?:the\s*luc|ai|than\s*mat)\s*-\s*\d+')
                    .hasMatch(f) ||
                f.contains('mot chut qua nho') ||
                f.contains('ngai va ta la quan');
          })) {
        final maxX = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
        await gameGesture((maxX * 0.5).clamp(200.0, 540.0), maxY * 0.78);
      } else if (_hasLabels(screen, ['Xác nhận']) &&
          !_hasLabels(screen, ['Hủy']) &&
          !_hasQuanPhuSpendGuard(screen) &&
          !screen.any((i) =>
              RegExp(r'\b(?:knb|nguyen bao|vnd|nap)\b').hasMatch(foldVietnamese(i.text)))) {
        // Safe single-button informational modal (e.g. expired Tiểu Sư Gia card notice).
        await tapRecognizedText(screen, 'Xác nhận');
      } else if (_hasLabels(screen, ['Thoát'])) {
        final curSig = screen.take(6).map((e) => foldVietnamese(e.text)).join('|');
        if (curSig.isNotEmpty && curSig == lastExitSig) {
          // A modal is blocking the Thoát button behind it; dismiss modal first!
          if (!await closeDialog()) {
            await tapGameBack();
          }
        } else {
          lastExitSig = curSig;
          await tapRecognizedText(screen, 'Thoát');
        }
      } else if (attempt.isEven) {
        // Most game sub-screens (Binh khố, Thư viện, Nhà lao, etc.) exit via top-right dragon back.
        if (!await tapGameBack() && !await closeDialog() && screen.isNotEmpty) {
          final recheck = await tryScan();
          if (_isEstateHome(recheck)) return true;
          final maxX = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          // Tap neutral sky zone (0.36*H), never 0.75*H which hits Trận Chí Tôn / Hoa An.
          await gameGesture((maxX * 0.5).clamp(200.0, 540.0), maxY * 0.36);
        }
      } else if (!await closeDialog()) {
        if (!await tapGameBack() && screen.isNotEmpty) {
          final recheck = await tryScan();
          if (_isEstateHome(recheck)) return true;
          final maxX = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
          final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
          await gameGesture((maxX * 0.5).clamp(200.0, 540.0), maxY * 0.36);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 550));
    }
    if (cancelled) return false;
    final beforeFallback = await tryScan();
    if (_isEstateHome(beforeFallback)) return true;
    if (_isReturnToServerDialog(beforeFallback) || _isExitGameDialog(beforeFallback)) {
      await tapRecognizedText(beforeFallback, 'Hủy');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final home = await _waitForEstate(muteNotice: muteNotice);
      return home.isNotEmpty;
    }
    if (_hasLabels(beforeFallback, ['Về Phủ'])) {
      await tapRecognizedText(beforeFallback, 'Về Phủ');
      final home = await _waitForEstate(muteNotice: muteNotice);
      return home.isNotEmpty;
    }
    // NEVER press Android hardware back when main navigation tabs are visible (that exits the game!).
    if (_hasLabels(beforeFallback, ['Phủ Trạch', 'Kinh Thành'])) {
      await tapRecognizedText(beforeFallback, 'Phủ Trạch');
      final home = await _waitForEstate(muteNotice: muteNotice);
      return home.isNotEmpty;
    }
    await openGame();
    final home = await _waitForEstate(muteNotice: muteNotice);
    return home.isNotEmpty;
  }

  Future<List<GameText>> safeScan() => _waitForScreen(
        (items) => items.isNotEmpty,
        timeout: const Duration(seconds: 4),
      );

  bool _hasGeneralSpendGuard(List<GameText> screen) => screen.any((item) {
        final f = foldVietnamese(item.text);
        return f.contains('nguyen bao') ||
            f.contains('knb') ||
            f.contains('tieu hao') ||
            f.contains('phuc sinh') ||
            f.contains('thu khieu chien') ||
            f.contains('thu dien vo') ||
            f.contains('thu xuat chien') ||
            f.contains('khong du luot') ||
            f.contains('nap them') ||
            f.contains('mua luot');
      });

  Future<bool> _dismissGenericReward(List<GameText> screen) async {
    if (_isEstateHome(screen) || _hasLabels(screen, ['Về Phủ', 'Kinh Thành'])) {
      return false;
    }
    if (!screen.any((item) {
      final f = foldVietnamese(item.text);
      return f.contains('chuc mung') ||
          f.contains('nhan duoc') ||
          f.contains('nhan vao cho bat ky') ||
          f.contains('nhap cho trong');
    })) {
      return false;
    }
    if (_hasLabels(screen, ['Xác nhận'])) {
      return tapRecognizedText(screen, 'Xác nhận');
    }
    final maxX = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    return gameGesture((maxX * 0.5).clamp(200.0, 540.0), maxY * 0.78);
  }

  Future<bool> _cancelSpendDialogIfPresent(List<GameText> screen) async {
    if (!_hasGeneralSpendGuard(screen)) return false;
    // Require an actual dialog action button so static background text (e.g.
    // Ngân Hiệu's "Mở Rộng | Tiêu hao 1000 để mở rộng") never falsely triggers abort.
    final isDialog = _hasLabels(screen, ['Hủy']) ||
        _hasLabels(screen, ['Đóng']) ||
        _hasLabels(screen, ['Xác nhận']) ||
        _hasLabels(screen, ['Xác định']);
    if (!isDialog) return false;
    if (_hasLabels(screen, ['Hủy'])) {
      await tapRecognizedText(screen, 'Hủy');
    } else if (_hasLabels(screen, ['Đóng'])) {
      await tapRecognizedText(screen, 'Đóng');
    } else if (screen.isNotEmpty) {
      final maxX = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      await gameGesture((maxX * 0.90).clamp(500.0, 1000.0), 160.0);
    }
    await Future<void>.delayed(const Duration(milliseconds: 450));
    return true;
  }

  /// Ngân hiệu: vào Kinh Thành -> Ngân Hiệu, đóng hướng dẫn lần đầu (nếu có),
  /// bấm Phái Nhanh để xếp Tri Kỷ và bấm Tiếp Đãi miễn phí (tuyệt đối không tiêu KNB).
  Future<TaskExecution> runBankExchange({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask('Ngân Hiệu', aliases: const ['Ngân hiệu', 'Ngan Hieu'])) {
      return uncertain();
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));

    bool isBankTutorial(List<GameText> items) => items.any((i) {
          final f = foldVietnamese(i.text);
          return f.contains('cho se dua vao tong') ||
              f.contains('phai tri ky xong') ||
              f.contains('ngoai do than mat') ||
              f.contains('mo rong ngan hieu de tang') ||
              f.contains('nhan nut de phai tri ky');
        });

    int? parseServeRemaining(List<GameText> items) {
      for (final item in items) {
        final f = foldVietnamese(item.text);
        final m = RegExp(r'tiep\s*da[ij]?\s*:\s*(\d+)\s*/\s*(\d+)').firstMatch(f);
        if (m != null) return int.tryParse(m.group(1) ?? '');
      }
      return null;
    }

    // 1. Dismiss any first-time yellow Ngân Hiệu tutorial overlays cleanly.
    var screen = await safeScan();
    for (var tut = 0; tut < 6 && !cancelled && isBankTutorial(screen); tut++) {
      final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      final w = maxR > 540 ? maxR : 720.0;
      final h = maxY > 1200 ? maxY : 1600.0;
      await gameGesture(w * 0.50, h * 0.36);
      await Future<void>.delayed(const Duration(milliseconds: 650));
      screen = await safeScan();
    }

    var triedQuickSeat = false;
    for (var step = 0; step < 16 && !cancelled; step++) {
      if (step > 0) screen = await safeScan();
      if (screen.isEmpty) return uncertain();
      if (await _cancelSpendDialogIfPresent(screen)) break;

      // 2. If empty seat ("Nhấn để phái") exists, tap "Phái Nhanh" first.
      if (!triedQuickSeat &&
          screen.any((i) => containsText(i.text, 'nhan de phai'))) {
        final quickSeat = screen.where((i) {
          final f = foldVietnamese(i.text);
          return f == 'phai nhanh' || f.startsWith('phai nhanh');
        }).firstOrNull;
        if (quickSeat != null) {
          triedQuickSeat = true;
          final f = foldVietnamese(quickSeat.text);
          // ML Kit often merges "Phái Nhanh" + "Đổi Thu Nhập" into one bounding box;
          // tap the left quarter to hit "Phái Nhanh" specifically.
          final tapX = f.contains('doi thu nhap')
              ? quickSeat.left + (quickSeat.right - quickSeat.left) * 0.24
              : quickSeat.x;
          if (!await gameGesture(tapX, quickSeat.y)) return uncertain();
          await Future<void>.delayed(const Duration(milliseconds: 700));
          final afterSeat = await safeScan();
          if (await _cancelSpendDialogIfPresent(afterSeat)) break;
          // On accounts with empty seats, "Phái Nhanh" opens the "Chọn Tri Kỷ" modal.
          // Dispatch the top highest-intimacy confidant, then return cleanly to Ngân Hiệu.
          final pickTitle = afterSeat
              .where((i) => matchesText(i.text, 'Chọn Tri Kỷ'))
              .firstOrNull;
          if (pickTitle != null) {
            final maxR = afterSeat
                .map((e) => e.right)
                .reduce((a, b) => a > b ? a : b);
            final w = (pickTitle.x > 300 ? pickTitle.x * 2 : maxR)
                .clamp(720.0, 1440.0);
            final dispatchBtn = afterSeat.where((i) {
              if (i.y <= pickTitle.y) return false;
              final tf = foldVietnamese(i.text);
              return tf == 'phai' ||
                  tf == 'phai di' ||
                  tf == 'phai nhanh' ||
                  tf == 'xac dinh phai' ||
                  tf == 'xac nhan';
            }).firstOrNull;
            if (dispatchBtn != null) {
              await gameGesture(dispatchBtn.x, dispatchBtn.y);
            } else {
              // Tap the right-side "Phái" button on the first confidant card.
              final firstCardAnchor = afterSeat.where((i) {
                if (i.y <= pickTitle.y + 120) return false;
                final tf = foldVietnamese(i.text);
                return tf.startsWith('do than mat') ||
                    tf.startsWith('buff kinh doanh');
              }).firstOrNull;
              if (firstCardAnchor != null) {
                await gameGesture(w * 0.835, firstCardAnchor.y + 18);
              }
            }
            await Future<void>.delayed(const Duration(milliseconds: 650));
            final afterPick = await safeScan();
            final stillPick = afterPick
                .where((i) => matchesText(i.text, 'Chọn Tri Kỷ'))
                .firstOrNull;
            if (stillPick != null) {
              await gameGesture(w * 0.90, stillPick.y);
              await Future<void>.delayed(const Duration(milliseconds: 550));
            }
          } else if (_hasLabels(afterSeat, ['Xác nhận']) &&
              !_hasQuanPhuSpendGuard(afterSeat)) {
            await tapRecognizedText(afterSeat, 'Xác nhận');
            await Future<void>.delayed(const Duration(milliseconds: 650));
          }
          count++;
          continue;
        }
      }

      // 3. Tap "Tiếp Đãi" while free serve attempts > 0 (and income > 0 or seat filled).
      final serveRem = parseServeRemaining(screen);
      final zeroIncome = screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('thu nhapx0') || f.contains('thu nhap x0');
      });
      if (serveRem != null && serveRem > 0 && !zeroIncome) {
        final serveBtn = screen.where((i) {
          final f = foldVietnamese(i.text);
          return RegExp(r'^t[il]e?p\s*d[aeou0][ij]?$').hasMatch(f) ||
              f == 'tiep dai';
        }).firstOrNull;
        if (serveBtn != null) {
          if (!await gameGesture(serveBtn.x, serveBtn.y)) return uncertain();
          await Future<void>.delayed(const Duration(milliseconds: 550));
          final afterServe = await safeScan();
          if (await _cancelSpendDialogIfPresent(afterServe)) break;
          await _dismissGenericReward(afterServe);
          count++;
          continue;
        }
      }

      // 4. Fallback for generic free claim buttons if present.
      final btn = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'nhan' ||
            f == 'nhan nhanh' ||
            f == 'thu' ||
            f == 'thu thap' ||
            f == 'mien phi' ||
            f == 'doi mien phi';
      }).firstOrNull;
      if (btn == null) break;
      if (!await gameGesture(btn.x, btn.y)) return uncertain();
      await Future<void>.delayed(const Duration(milliseconds: 650));
      final after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      await _dismissGenericReward(after);
      count++;
    }
    if (!await _returnFromCityTask(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Liên minh: phụ đạo nhanh, nhận thưởng Nạp/Tranh Bá, đánh Boss LM miễn phí & xây dựng (nếu bật).
  Future<TaskExecution> runAlliance({
    required AllianceTaskConfig config,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask('Liên Minh', aliases: const ['Liên minh', 'Lien Minh'])) {
      return uncertain();
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));

    Future<void> tapFreeLoop(List<String> labels, {int maxSteps = 5}) async {
      for (var step = 0; step < maxSteps && !cancelled; step++) {
        final screen = await safeScan();
        if (screen.isEmpty) break;
        if (await _cancelSpendDialogIfPresent(screen)) break;
        final btn = screen.where((item) {
          final f = foldVietnamese(item.text);
          return labels.any((l) => f == l || f.contains(l));
        }).firstOrNull;
        if (btn == null) break;
        if (!await gameGesture(btn.x, btn.y)) break;
        await Future<void>.delayed(const Duration(milliseconds: 650));
        final after = await safeScan();
        if (await _cancelSpendDialogIfPresent(after)) break;
        await _dismissGenericReward(after);
        count++;
      }
    }

    final hub = await safeScan();
    if (hub.isEmpty) return uncertain();
    // If not in an alliance yet, return cleanly.
    if (hub.any((i) {
      final f = foldVietnamese(i.text);
      return f.contains('gia nhap lien minh') || f.contains('tao lien minh');
    })) {
      await _returnFromCityTask(tapGameBack);
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }

    if (config.claimRewards) {
      await tapFreeLoop(const ['nhan nhanh', 'nhan thuong', 'nhan'], maxSteps: 4);
    }
    if (config.quickTutor) {
      final s = await safeScan();
      if (_hasLabels(s, ['Phụ đạo']) || _hasLabels(s, ['Phụ đạo nhanh'])) {
        await tapRecognizedText(
          s,
          _hasLabels(s, ['Phụ đạo nhanh']) ? 'Phụ đạo nhanh' : 'Phụ đạo',
        );
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await tapFreeLoop(const ['phu dao nhanh', 'phu dao'], maxSteps: 3);
      }
    }
    const itemBuildModes = {'item', 'item_400', 'item_1200'};
    if (itemBuildModes.contains(config.buildMode.trim().toLowerCase())) {
      final s = await safeScan();
      if (_hasLabels(s, ['Xây dựng'])) {
        await tapRecognizedText(s, 'Xây dựng');
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await tapFreeLoop(const ['xay dung so cap', 'xay dung vat pham', 'mien phi'], maxSteps: 2);
        await tapGameBack();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    if (config.bossMain || config.bossElite) {
      final s = await safeScan();
      final bossEntry = _hasLabels(s, ['Phó Bản'])
          ? 'Phó Bản'
          : (_hasLabels(s, ['Boss Liên Minh']) ? 'Boss Liên Minh' : null);
      if (bossEntry != null) {
        await tapRecognizedText(s, bossEntry);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        await tapFreeLoop(const ['cong kich', 'chien dau', 'tan cong', 'vao'], maxSteps: 6);
        await tapGameBack();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    if (!await _returnFromCityTask(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Nha môn: đánh lượt miễn phí qua Truy bắt nhanh (không mua buff, không tiêu KNB / Thư).
  Future<TaskExecution> runYamen({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask('Nha Môn', aliases: const ['Nha môn', 'Nha Mon'])) {
      return uncertain();
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));

    Future<bool> dismissTutorialIfPresent(List<GameText> items) async {
      if (!items.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('nhap vao trang tiep theo') ||
            f.contains('hoan nghenh dai nhan');
      })) {
        return false;
      }
      final maxR = items.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final maxY = items.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      await gameGesture((maxR * 0.5).clamp(240.0, 540.0), maxY * 0.65);
      await Future<void>.delayed(const Duration(milliseconds: 550));
      return true;
    }

    for (var step = 0; step < 24 && !cancelled; step++) {
      final screen = await safeScan();
      if (screen.isEmpty) return uncertain();
      if (await dismissTutorialIfPresent(screen)) continue;

      // 1. Victory/Defeat summary screen: tap "Kết Thúc Luận Chiến" (never "Xét Lại Luận Chiến").
      final finishBtn = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f == 'ket thuc luan chien' ||
            f == 'ket thuc' ||
            (f.contains('ket thuc') && !f.contains('xet lai'));
      }).firstOrNull;
      if (finishBtn != null) {
        if (!await gameGesture(finishBtn.x, finishBtn.y)) return uncertain();
        count++;
        await Future<void>.delayed(const Duration(milliseconds: 800));
        continue;
      }

      // 2. "Chưa mua buff ... Có muốn tiếp tục chiến đấu" confirmation -> tap top-most "Xác nhận".
      final noBuffPrompt = screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('chua mua buff') ||
            f.contains('chua chon buff') ||
            f.contains('co muon tiep tuc chien dau');
      });
      if (noBuffPrompt) {
        final confirms = screen
            .where((i) => matchesText(i.text, 'Xác nhận'))
            .toList()
          ..sort((a, b) => a.y.compareTo(b.y));
        if (confirms.isEmpty) break;
        if (!await gameGesture(confirms.first.x, confirms.first.y)) {
          return uncertain();
        }
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        continue;
      }

      // 3. "Truy bắt nhanh" buff modal (0 buffs checked by default -> 0 KNB): tap "Xác nhận".
      final quickArrestModal = screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('co muon dung truy bat nhanh') ||
            f.contains('moi chon buff tu dong mua');
      });
      if (quickArrestModal) {
        final confirm = screen
            .where((i) => matchesText(i.text, 'Xác nhận'))
            .firstOrNull;
        if (confirm == null) break;
        if (!await gameGesture(confirm.x, confirm.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 700));
        continue;
      }

      // 4. Reject any actual spend dialog (e.g. "Thư xuất chiến" / KNB refill when out of free turns).
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        continue;
      }

      // 5. Proposal modal ("Bẩm Đại Nhân, có muốn truy bắt Môn Khách của ...") -> tap "1.Chuẩn tấu".
      final approve = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f.contains('chuan tau');
      }).firstOrNull;
      if (approve != null) {
        if (!await gameGesture(approve.x, approve.y)) return uncertain();
        await _waitForScreen(
          (items) =>
              items.any((i) => matchesText(i.text, 'Truy bắt')) ||
              items.any((i) => foldVietnamese(i.text).contains('truy bat nhanh')) ||
              _hasGeneralSpendGuard(items),
          timeout: const Duration(seconds: 5),
        );
        continue;
      }

      // 6. Inside "Truy bắt" battle screen (exact header match, never proposal prose) -> tap "Truy bắt nhanh".
      final isArrestScreen = screen.any((i) => matchesText(i.text, 'Truy bắt'));
      if (isArrestScreen) {
        final quickBtn = screen.where((i) {
          final f = foldVietnamese(i.text);
          return f == 'truy bat nhanh' ||
              (f == 'truy bat' && i.y > 400);
        }).firstOrNull;
        if (quickBtn != null) {
          if (!await gameGesture(quickBtn.x, quickBtn.y)) return uncertain();
          await Future<void>.delayed(const Duration(milliseconds: 750));
          continue;
        }
        // Fallback: tap "nhanh" right below the 3 portraits on Truy bắt screen.
        final nhanhBtn = screen.where((i) =>
            foldVietnamese(i.text) == 'nhanh' && i.y > 400 && i.y < 1400).firstOrNull;
        if (nhanhBtn != null) {
          if (!await gameGesture(nhanhBtn.x, nhanhBtn.y)) return uncertain();
          await Future<void>.delayed(const Duration(milliseconds: 750));
          continue;
        }
        // Still animating battle: wait briefly then rescan.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        continue;
      }

      // 7. Main Nha môn hall: if retainer is waiting ("tiến đến tham kiến"), tap speech bubble!
      //    If on cooldown (e.g. "00:59:xx" or "Hôm nay đã hết"), stop safely without spending Thư.
      final onCooldown = screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('da het') ||
            f.contains('thu xuat chien') ||
            f.contains('thu khieu chien') ||
            RegExp(r'0[0-9]:[0-5][0-9]:[0-5][0-9]').hasMatch(f);
      });
      if (onCooldown) break;

      final retainerBubble = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f.contains('tien den') ||
            f.contains('tham kien') ||
            f.contains('mon ha dai nhan') ||
            f.contains('xin xuat chien');
      }).firstOrNull;
      if (retainerBubble != null) {
        if (!await gameGesture(retainerBubble.x, retainerBubble.y)) {
          return uncertain();
        }
        // Wait for the "1.Chuẩn tấu" proposal modal or Truy bắt screen to finish popping up.
        await _waitForScreen(
          (items) =>
              items.any((i) => foldVietnamese(i.text).contains('chuan tau')) ||
              items.any((i) => matchesText(i.text, 'Truy bắt')) ||
              _hasGeneralSpendGuard(items),
          timeout: const Duration(seconds: 5),
        );
        continue;
      }

      // Fallback explicit battle buttons if present.
      final btn = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'bat dau' ||
            f == 'xuat chien' ||
            f == 'khieu chien' ||
            f == 'chien dau' ||
            f == 'tiep tuc' ||
            f == 'bo qua';
      }).firstOrNull;
      if (btn == null) break;
      if (!await gameGesture(btn.x, btn.y)) return uncertain();
      await Future<void>.delayed(const Duration(milliseconds: 850));
      final after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
    }

    if (!await _returnFromCityTask(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Diễn võ đường: đóng hướng dẫn Sư Gia (nếu có), đánh lượt miễn phí, tuyệt đối không tiêu KNB / Thư.
  Future<TaskExecution> runArena({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask(
      'Diễn Võ',
      aliases: const ['Diễn Võ Đường', 'Diễn võ', 'Dien Vo'],
    )) {
      return uncertain();
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));

    for (var step = 0; step < 22 && !cancelled; step++) {
      final screen = await safeScan();
      if (screen.isEmpty) return uncertain();

      // Dismiss Sư Gia first-time tutorial ("*Nhấp vào trang tiếp theo").
      if (screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('nhap vao trang tiep theo') ||
            f.contains('hoan nghenh dai nhan');
      })) {
        final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
        await gameGesture((maxR * 0.5).clamp(240.0, 540.0), maxY * 0.65);
        await Future<void>.delayed(const Duration(milliseconds: 550));
        continue;
      }

      final finishBtn = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f == 'ket thuc luan chien' ||
            f == 'ket thuc' ||
            (f.contains('ket thuc') && !f.contains('xet lai'));
      }).firstOrNull;
      if (finishBtn != null) {
        if (!await gameGesture(finishBtn.x, finishBtn.y)) return uncertain();
        count++;
        await Future<void>.delayed(const Duration(milliseconds: 800));
        continue;
      }

      if (screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('chua mua buff') ||
            f.contains('chua chon buff') ||
            f.contains('co muon tiep tuc chien dau');
      })) {
        final confirms = screen
            .where((i) => matchesText(i.text, 'Xác nhận'))
            .toList()
          ..sort((a, b) => a.y.compareTo(b.y));
        if (confirms.isEmpty) break;
        if (!await gameGesture(confirms.first.x, confirms.first.y)) {
          return uncertain();
        }
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        continue;
      }

      if (screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('co muon dung truy bat nhanh') ||
            f.contains('moi chon buff tu dong mua');
      })) {
        final confirm = screen
            .where((i) => matchesText(i.text, 'Xác nhận'))
            .firstOrNull;
        if (confirm == null) break;
        if (!await gameGesture(confirm.x, confirm.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 700));
        continue;
      }

      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        count++;
        continue;
      }

      // Check free turns remaining ("Hôm nay xuất chiến: 4/4"); stop on 0/4 or cooldown.
      final freeTurnText = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f.contains('hom nay xuat chien');
      }).firstOrNull;
      if (freeTurnText != null) {
        final m = RegExp(r'(\d+)\s*/\s*(\d+)').firstMatch(freeTurnText.text);
        final rem = m != null ? int.tryParse(m.group(1) ?? '') : null;
        if (rem != null && rem <= 0) break;
      }
      final onCooldown = screen.any((i) {
        final f = foldVietnamese(i.text);
        return RegExp(r'0[0-9]:[0-5][0-9]:[0-5][0-9]').hasMatch(f);
      });
      if (onCooldown) break;

      final approve = screen.where((i) => foldVietnamese(i.text).contains('chuan tau')).firstOrNull;
      if (approve != null) {
        if (!await gameGesture(approve.x, approve.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 850));
        continue;
      }

      final quickBattle = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f == 'truy bat nhanh' ||
            (f == 'truy bat' && i.y > 400) ||
            f == 'chien dau nhanh' ||
            f == 'bo qua';
      }).firstOrNull;
      if (quickBattle != null) {
        if (!await gameGesture(quickBattle.x, quickBattle.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 750));
        continue;
      }

      final bubble = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f.contains('xin x') ||
            f.contains('xuat chien') ||
            f.contains('tien den') ||
            f.contains('tham kien');
      }).firstOrNull;
      if (bubble != null) {
        if (!await gameGesture(bubble.x, bubble.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 800));
        continue;
      }

      final btn = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'nhan thuong' ||
            f == 'nhan' ||
            f == 'thinh giao' ||
            f == 'luyen tap' ||
            f == 'tham gia' ||
            f == 'phai' ||
            f == 'khieu chien';
      }).firstOrNull;
      if (btn == null) break;
      if (!await gameGesture(btn.x, btn.y)) return uncertain();
      await Future<void>.delayed(const Duration(milliseconds: 750));
      final after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      count++;
    }

    if (!await _returnFromCityTask(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  bool _isFuBanScreen(List<GameText> items) {
    if (items.isEmpty) return false;
    if (_isEstateHome(items) || _hasLabels(items, ['Về Phủ', 'Kinh Thành'])) {
      return false;
    }
    final maxY = items.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;
    final hasTopHeader = _resolveLabelMatches(items, 'Phụ Bản')
        .any((m) => m.item.y < screenH * 0.18);
    return hasTopHeader ||
        items.any((i) {
          final f = foldVietnamese(i.text);
          return f.contains('tranh doat tai nguyen') ||
              f.contains('nhat ky duong thien') ||
              f.contains('phong ngu dich') ||
              f.contains('cuu tu doat dich') ||
              f.contains('tam phien');
        });
  }

  Future<bool> _openFuBanTab() async {
    final current = await safeScan();
    if (current.isEmpty) return false;
    if (_isFuBanScreen(current)) return true;
    final tabBtns = _resolveLabelMatches(current, 'Phụ Bản');
    double tabX;
    double tabY;
    if (tabBtns.isNotEmpty) {
      tabBtns.sort((a, b) => b.tapY.compareTo(a.tapY));
      tabX = tabBtns.first.tapX;
      tabY = tabBtns.first.tapY;
    } else {
      final maxR = current.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final maxY = current.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      final w = maxR > 500 ? maxR : 720.0;
      final h = maxY > 900 ? maxY * 1.04 : 1600.0;
      tabX = w * 0.72;
      tabY = h * 0.965;
    }
    if (!await gameGesture(tabX, tabY)) {
      return false;
    }
    final opened = await _waitForScreen(
      _isFuBanScreen,
      timeout: const Duration(seconds: 6),
    );
    return opened.isNotEmpty;
  }

  Future<bool> _returnFromFuBan(Future<bool> Function() tapGameBack) async {
    for (var step = 0; step < 3 && !cancelled; step++) {
      final cur = await safeScan();
      if (_isEstateHome(cur)) return true;
      if (_hasLabels(cur, ['Phủ Trạch', 'Phụ Bản'])) {
        if (await tapRecognizedText(cur, 'Phủ Trạch') &&
            (await _waitForScreen(_isEstateHome, timeout: const Duration(seconds: 5)))
                .isNotEmpty) {
          return true;
        }
      }
      await tapGameBack();
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
    return (await _waitForScreen(_isEstateHome, timeout: const Duration(seconds: 4)))
        .isNotEmpty;
  }

  /// Mỏ tài nguyên (Phụ Bản -> Tranh Đoạt Tài Nguyên): thu hoạch mỏ sẵn có & chiếm mỏ trống ở các khu 1–4.
  Future<TaskExecution> runResourceMines({
    required List<int> zones,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openFuBanTab()) return uncertain();
    await Future<void>.delayed(const Duration(milliseconds: 600));

    var screen = await safeScan();
    GameText? findMineBanner(List<GameText> items) => items.where((i) {
          final f = foldVietnamese(i.text);
          return f.contains('tranh doat tai nguyen') ||
              f.contains('tranh doat') ||
              f.contains('mo tai nguyen');
        }).firstOrNull;
    var mineBanner = findMineBanner(screen);
    for (var scroll = 0; scroll < 3 && mineBanner == null && !cancelled && screen.isNotEmpty; scroll++) {
      final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
      final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
      final w = maxR > 500 ? maxR : 720.0;
      final h = maxY > 900 ? maxY * 1.04 : 1600.0;
      await gameGesture(
        w * 0.5,
        h * 0.72,
        endX: w * 0.5,
        endY: h * 0.28,
        durationMs: 360,
        holdAtEnd: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 450));
      screen = await safeScan();
      mineBanner = findMineBanner(screen);
    }
    if (mineBanner == null) {
      await _returnFromFuBan(tapGameBack);
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }

    if (!await gameGesture(mineBanner.x, mineBanner.y)) {
      await _returnFromFuBan(tapGameBack);
      return uncertain();
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));

    bool isMineOpened(List<GameText> items) {
      if (items.isEmpty) return false;
      final stillFuBanList = items.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('nhat ky duong thien') || f.contains('phong ngu dich');
      });
      if (stillFuBanList) return false;
      return items.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('tranh doat') ||
            f.contains('khu 1') ||
            f.contains('khu 2') ||
            f.contains('khu vuc') ||
            f == 'thu hoach' ||
            f == 'thu thap' ||
            f == 'chiem linh' ||
            f == 'khai thac';
      });
    }

    final enteredMine = await _waitForScreen(
      isMineOpened,
      timeout: const Duration(seconds: 5),
    );
    if (enteredMine.isEmpty) {
      await _returnFromFuBan(tapGameBack);
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }

    String screenSig(List<GameText> items) =>
        items.map((e) => foldVietnamese(e.text)).join('|');

    final targetZones = zones.isEmpty ? const [1, 2, 3, 4] : zones;
    for (final z in targetZones) {
      if (cancelled) break;
      screen = await safeScan();
      if (screen.isEmpty) break;
      if (await _cancelSpendDialogIfPresent(screen)) break;

      final zoneBtn = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f == 'khu $z' || f.contains('khu vuc $z');
      }).firstOrNull;
      if (zoneBtn != null) {
        await gameGesture(zoneBtn.x, zoneBtn.y);
        await Future<void>.delayed(const Duration(milliseconds: 650));
        screen = await safeScan();
      }

      var noOpStreak = 0;
      for (var step = 0; step < 4 && !cancelled; step++) {
        if (await _cancelSpendDialogIfPresent(screen)) break;
        if (await _dismissGenericReward(screen)) {
          await Future<void>.delayed(const Duration(milliseconds: 450));
          screen = await safeScan();
          continue;
        }
        final actionBtn = screen.where((item) {
          final f = foldVietnamese(item.text);
          return f == 'thu hoach' ||
              f == 'thu thap' ||
              f == 'nhan' ||
              f == 'chiem linh' ||
              f == 'khai thac' ||
              f == 'phai' ||
              f == 'xac nhan phai';
        }).firstOrNull;
        if (actionBtn == null) break;
        final beforeSig = screenSig(screen);
        if (!await gameGesture(actionBtn.x, actionBtn.y)) break;
        await Future<void>.delayed(const Duration(milliseconds: 700));
        var after = await safeScan();
        if (await _cancelSpendDialogIfPresent(after)) break;
        final dismissedReward = await _dismissGenericReward(after);
        if (dismissedReward) {
          await Future<void>.delayed(const Duration(milliseconds: 450));
          after = await safeScan();
        }
        final afterSig = screenSig(after);
        final changed = dismissedReward || (afterSig.isNotEmpty && afterSig != beforeSig);
        screen = after;
        if (changed) {
          count++;
          noOpStreak = 0;
        } else {
          noOpStreak++;
          if (noOpStreak >= 2) break;
        }
      }
    }

    if (!await _returnFromFuBan(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Boss Giờ Vàng (mở từ tab Phụ Bản):
  /// - Mông Cổ (Phòng Ngự Địch): **12:00–13:59 giờ VN** hằng ngày
  /// - Cát Nhĩ Đan (Cửu Tử Đoạt Đích T2–T6) / Tam Phiên (T7–CN): **20:00–20:59 giờ VN**
  Future<TaskExecution> runGoldenHourBoss({
    required bool isEveningBoss,
    int retainerLimit = 0,
    DateTime? utcNow,
    required Future<bool> Function() tapGameBack,
  }) async {
    final inWindow = isEveningBoss
        ? AutoScheduler.isCatNhiDanWindowVn(utcNow)
        : AutoScheduler.isMongCoWindowVn(utcNow);
    if (!inWindow) {
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }

    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    final bossTitle =
        isEveningBoss ? AutoScheduler.eveningBossNameVn(utcNow) : 'Mông Cổ';

    if (!await _openFuBanTab()) return uncertain();
    await Future<void>.delayed(const Duration(milliseconds: 700));

    var screen = await safeScan();
    final bossTab = screen.where((i) {
      final f = foldVietnamese(i.text);
      return f.contains(foldVietnamese(bossTitle)) ||
          (!isEveningBoss && (f.contains('mong co') || f.contains('phong ngu dich'))) ||
          (isEveningBoss &&
              (f.contains('cat nhi dan') ||
                  f.contains('cuu tu doat dich') ||
                  f.contains('tam phien')));
    }).firstOrNull;
    if (bossTab != null) {
      await gameGesture(bossTab.x, bossTab.y);
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }

    final maxHits = retainerLimit > 0 ? retainerLimit : 15;
    for (var step = 0; step < maxHits && !cancelled; step++) {
      screen = await safeScan();
      if (screen.isEmpty) break;
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        continue;
      }
      final hitBtn = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'cong kich' ||
            f == 'tan cong' ||
            f == 'chien dau' ||
            f == 'xuat chien' ||
            f == 'vao' ||
            f == 'nhanh';
      }).firstOrNull;
      if (hitBtn == null) break;
      if (!await gameGesture(hitBtn.x, hitBtn.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 750));
      final after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      count++;
    }

    if (!await _returnFromFuBan(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Phúc lợi (Điểm danh hằng ngày, Thẻ tháng/Thẻ năm, Quà miễn phí — tuyệt đối không nạp/tiêu KNB).
  Future<TaskExecution> runWelfareClaim({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    var home = await safeScan();
    if (!_isEstateHome(home)) {
      if (!await recoverToEstate(
        tapGameBack: tapGameBack,
        closeDialog: () => tapGameBack(),
        muteNotice: (_) async => false,
      )) {
        return uncertain();
      }
      home = await safeScan();
    }
    // Prefer "Hoạt Động Phúc Lợi" (Row 1 stacked icon ONLY, y <= 0.27*H); never tap
    // Row 2 ("Phúc Lợi Quảng Cáo") or "Phúc Lợi Nạp Đầu" / "Thẻ Đặc Quyền".
    final maxR = home.isEmpty
        ? 720.0
        : home.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = home.isEmpty
        ? 1600.0
        : home.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final screenW = maxR > 500 ? maxR : 720.0;
    final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;
    final row1MaxY = screenH * 0.27;
    final dxTol = (screenW * 0.125).clamp(90.0, 150.0);
    final dyTol = (screenH * 0.05).clamp(80.0, 130.0);
    bool isForbiddenWelfare(String f) =>
        f.contains('nap dau') ||
        f.contains('napdau') ||
        f.contains('nap ') ||
        f.contains('quang') ||
        f.contains('queng') ||
        f.contains('cao') ||
        f.contains('the dac') ||
        f.contains('quyen');
    final hoatDongHeaders = home.where((i) {
      if (i.y > row1MaxY) return false;
      final f = foldVietnamese(i.text);
      return !isForbiddenWelfare(f) &&
          (f == 'hoat dong' ||
              f == 'hoatdong' ||
              f == 'moat dong' ||
              f == 'moatdong' ||
              f == 'coat dong' ||
              f == 'hoat dong phuc loi');
    }).toList();
    GameText? btn = home.where((i) {
      if (i.y > row1MaxY) return false;
      final f = foldVietnamese(i.text);
      if (isForbiddenWelfare(f)) return false;
      if (f == 'hoat dong phuc loi') return true;
      final looksPhucLoi = RegExp(r'^[pf]h?[uij]?(?:c|e)\s*l[o0][ij]$').hasMatch(f) ||
          f == 'phuc loi';
      if (looksPhucLoi && hoatDongHeaders.isNotEmpty) {
        return hoatDongHeaders.any(
          (hd) => (hd.x - i.x).abs() <= dxTol && i.y >= hd.y - 12 && i.y <= hd.y + dyTol,
        );
      }
      return false;
    }).firstOrNull;
    btn ??= hoatDongHeaders
        .where((hd) => home.any((other) {
              final of = foldVietnamese(other.text);
              return !isForbiddenWelfare(of) &&
                  (other.x - hd.x).abs() <= dxTol &&
                  other.y > hd.y &&
                  other.y <= hd.y + dyTol &&
                  (of.contains('phuc') || of.contains('phue') || of.contains('loi'));
            }))
        .firstOrNull;
    btn ??= home.where((i) {
      if (i.y > row1MaxY) return false;
      final f = foldVietnamese(i.text);
      return f == 'phuc loi' &&
          !home.any((other) {
            final of = foldVietnamese(other.text);
            return isForbiddenWelfare(of) &&
                (other.x - i.x).abs() <= dxTol &&
                (other.y - i.y).abs() <= dyTol;
          });
    }).firstOrNull;
    if (btn == null || !await gameGesture(btn.x, btn.y)) return uncertain();
    var opened = await _waitForScreen(
      (items) => items.isNotEmpty && !_isEstateHome(items),
      timeout: const Duration(seconds: 4),
    );
    if ((opened.isEmpty || _isEstateHome(opened)) && !cancelled) {
      // Icon graphic sits slightly above its label text; retry above label once.
      final retryY = (btn.y - btn.height * 1.2).clamp(screenH * 0.08, btn.y);
      if (await gameGesture(btn.x, retryY)) {
        opened = await _waitForScreen(
          (items) => items.isNotEmpty && !_isEstateHome(items),
          timeout: const Duration(seconds: 4),
        );
      }
    }
    if (opened.isEmpty || _isEstateHome(opened)) return uncertain();

    // If Hoạt Động Phúc Lợi opened onto its event-banner list (e.g. "Thưởng Hạn Giờ"),
    // enter "Thưởng Hạn Giờ" to claim free milestone rewards, then exit both layers cleanly.
    var enteredSubBanner = false;
    final subBanner = opened.where((i) {
      final f = foldVietnamese(i.text);
      return f.contains('thuong han gio') || f.contains('diem danh');
    }).firstOrNull;
    if (subBanner != null &&
        !opened.any((i) {
          final f = foldVietnamese(i.text);
          return f == 'diem danh' ||
              f == 'nhan' ||
              f == 'nhan nhanh' ||
              f == 'nhan thuong' ||
              f == 'nhan mien phi';
        })) {
      if (await gameGesture(subBanner.x, subBanner.y)) {
        await Future<void>.delayed(const Duration(milliseconds: 750));
        final subScreen = await safeScan();
        if (subScreen.isNotEmpty && !_isEstateHome(subScreen)) {
          opened = subScreen;
          enteredSubBanner = true;
        }
      }
    }

    String welfareSig(List<GameText> items) =>
        items.map((e) => foldVietnamese(e.text)).join('|');

    var noOpStreak = 0;
    for (var step = 0; step < 10 && !cancelled; step++) {
      final screen = step == 0 ? opened : await safeScan();
      if (screen.isEmpty || _isEstateHome(screen)) break;
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        continue;
      }
      final claims = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'diem danh' ||
            f == 'nhan' ||
            f == 'nhan nhanh' ||
            f == 'nhan thuong' ||
            f == 'nhan mien phi';
      }).toList();
      if (claims.isEmpty) break;
      final claim = claims.first;
      final beforeSig = welfareSig(screen);
      if (!await gameGesture(claim.x, claim.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      var after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      final dismissedReward = await _dismissGenericReward(after);
      if (dismissedReward) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        after = await safeScan();
      }
      final afterSig = welfareSig(after);
      final changed = dismissedReward || (afterSig.isNotEmpty && afterSig != beforeSig);
      if (changed) {
        count++;
        noOpStreak = 0;
      } else {
        noOpStreak++;
        if (noOpStreak >= 2) break;
      }
    }

    for (var back = 0; back < (enteredSubBanner ? 4 : 3) && !cancelled; back++) {
      final cur = await safeScan();
      if (_isEstateHome(cur)) break;
      if (back >= 2 && cur.isNotEmpty) {
        // Fallback close-X near top-right if back button didn't dismiss a modal.
        final w = cur.map((e) => e.right).reduce((a, b) => a > b ? a : b);
        final h = cur.map((e) => e.y).reduce((a, b) => a > b ? a : b) * 1.04;
        await gameGesture((w > 500 ? w : screenW) * 0.905, (h > 900 ? h : screenH) * 0.16);
      } else {
        await tapGameBack();
      }
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    final finalCheck = await safeScan();
    if (!_isEstateHome(finalCheck)) {
      return uncertain();
    }
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Parses the current "Độ sôi nổi hôm nay" score on the Thường Ngày screen.
  int? _parseDailyActivityPoints(List<GameText> screen) {
    final anchor = screen.where((i) {
      final f = foldVietnamese(i.text);
      return f.contains('do soi noi') || f.contains('soi noi hom nay');
    }).firstOrNull;
    if (anchor == null) return null;
    final maxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final w = maxR > 500 ? maxR : 720.0;
    final h = maxY > 900 ? maxY * 1.04 : 1600.0;
    final maxDy = (h * 0.13).clamp(240.0, 340.0);
    final maxDx = (w * 0.16).clamp(110.0, 190.0);
    final candidates = screen.where((i) {
      final f = foldVietnamese(i.text);
      if (!RegExp(r'^\d{1,3}$').hasMatch(f)) return false;
      final dy = i.y - anchor.y;
      final dx = (i.x - anchor.x).abs();
      return dy > 0 && dy <= maxDy && dx <= maxDx;
    }).toList()
      ..sort((a, b) => a.y.compareTo(b.y));
    if (candidates.isEmpty) return null;
    return int.tryParse(foldVietnamese(candidates.first.text));
  }

  /// NV Ngày & Thành tựu:
  /// 1. Nhận toàn bộ điểm nhiệm vụ hàng ngày (Nhận nhanh + các nút Nhận còn sót),
  /// 2. Mở toàn bộ rương mốc Độ sôi nổi đã mở khóa (10 / 30 / 60 / 100 / 140),
  /// 3. Chuyển sang tab "NV thành tựu" bên trong Thường Ngày để nhận thưởng thành tựu miễn phí.
  /// Chỉ tăng count khi có bằng chứng xác nhận (điểm sôi nổi tăng, popup thưởng hoặc nút biến mất).
  Future<TaskExecution> runDailyQuestsAndAchievements({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    var home = await safeScan();
    final isCityMap = _hasLabels(home, ['Về Phủ', 'Kinh Thành']);
    if (!_isEstateHome(home) && !isCityMap) {
      if (!await recoverToEstate(
        tapGameBack: tapGameBack,
        closeDialog: () => tapGameBack(),
        muteNotice: (_) async => false,
      )) {
        return uncertain();
      }
      home = await safeScan();
    }

    final maxR = home.isEmpty
        ? 720.0
        : home.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = home.isEmpty
        ? 1600.0
        : home.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final screenW = maxR > 500 ? maxR : 720.0;
    final screenH = maxY > 900 ? maxY * 1.04 : 1600.0;

    // Locate "Thường Ngày" icon on left rail (available on both Phủ Trạch and Kinh Thành).
    var entry = home.where((i) {
      final f = foldVietnamese(i.text);
      return f == 'nhiem vu' ||
          f == 'nv ngay' ||
          f == 'thuong ngay' ||
          f.contains('nhiem vu');
    }).firstOrNull;
    entry ??= home.where((i) {
      final f = foldVietnamese(i.text);
      return i.x <= screenW * 0.16 &&
          i.y >= screenH * 0.68 &&
          (f == 'ngay' || f == 'wgay' || f.contains('thuong'));
    }).firstOrNull;
    double? tapEntryX = entry?.x;
    double? tapEntryY = entry?.y;
    if (tapEntryX == null || tapEntryY == null) {
      // Geometric fallback below left-rail Đạo Cụ / Hòm Thư icon.
      final daoCu = home.where((i) {
        final f = foldVietnamese(i.text);
        return i.x <= screenW * 0.18 && (f == 'dao cu' || f == 'daocu');
      }).firstOrNull;
      final homThu = home.where((i) {
        final f = foldVietnamese(i.text);
        return i.x <= screenW * 0.18 && (f == 'hom thu' || f == 'homthu');
      }).firstOrNull;
      if (daoCu != null) {
        tapEntryX = daoCu.x;
        tapEntryY = (daoCu.y + screenH * 0.085).clamp(daoCu.y + 40.0, screenH * 0.90);
      } else if (homThu != null) {
        tapEntryX = homThu.x;
        tapEntryY = (homThu.y + screenH * 0.17).clamp(homThu.y + 80.0, screenH * 0.90);
      }
    }
    if (tapEntryX == null || tapEntryY == null) {
      return uncertain();
    }

    if (!await gameGesture(tapEntryX, tapEntryY)) return uncertain();
    await Future<void>.delayed(const Duration(milliseconds: 850));

    bool isDailyScreen(List<GameText> items) =>
        _hasLabels(items, ['Thường Ngày']) ||
        _hasLabels(items, ['NV Hàng Ngày']) ||
        _hasLabels(items, ['NV thành tựu']) ||
        items.any((i) => foldVietnamese(i.text).contains('do soi noi'));

    var screen = await _waitForScreen(isDailyScreen, timeout: const Duration(seconds: 5));
    if (screen.isEmpty) return uncertain();

    final curMaxR = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final curMaxY = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final w = curMaxR > 500 ? curMaxR : screenW;
    final h = curMaxY > 900 ? curMaxY * 1.04 : screenH;

    final stackDyMax = (h * 0.055).clamp(85.0, 140.0);
    final stackDxMax = (w * 0.08).clamp(70.0, 110.0);
    GameText? findStackedQuickClaim(List<GameText> items) => items.where((item) {
          if (foldVietnamese(item.text) != 'nhan') return false;
          return items.any((below) =>
              foldVietnamese(below.text) == 'nhanh' &&
              below.y > item.y &&
              below.y - item.y <= stackDyMax &&
              (below.x - item.x).abs() <= stackDxMax);
        }).firstOrNull;

    List<GameText> findRightClaimButtons(List<GameText> items) => items
        .where((item) {
          final f = foldVietnamese(item.text);
          if (item.x < w * 0.62) return false;
          return f == 'nhan' ||
              f == 'nhan thuong' ||
              f == 'nhan tat ca' ||
              f == 'mo ruong';
        })
        .toList()
      ..sort((a, b) => a.y.compareTo(b.y));

    // Step 1: Claim all completed daily quests on NV Hàng Ngày tab.
    for (var step = 0; step < 8 && !cancelled; step++) {
      if (screen.isEmpty || _isEstateHome(screen)) break;
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        screen = await safeScan();
        continue;
      }
      final beforeScore = _parseDailyActivityPoints(screen);
      final stackedQuick = findStackedQuickClaim(screen);
      final singleQuick = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'nhan nhanh' || f == 'nhan tat ca';
      }).firstOrNull;
      final rightBtns = findRightClaimButtons(screen);
      final claim = (step == 0 ? (stackedQuick ?? singleQuick) : null) ??
          (rightBtns.isNotEmpty ? rightBtns.first : null);
      if (claim == null) break;
      final isQuickTap = claim == stackedQuick || claim == singleQuick;
      final beforeBtnCount = rightBtns.length;
      if (!await gameGesture(claim.x, claim.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      var after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      final dismissedReward = await _dismissGenericReward(after);
      if (dismissedReward) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        after = await safeScan();
      }
      final afterScore = _parseDailyActivityPoints(after);
      final afterBtnCount = findRightClaimButtons(after).length;
      final scoreIncreased = beforeScore != null &&
          afterScore != null &&
          afterScore > beforeScore;
      final btnConsumed = beforeBtnCount > 0 && afterBtnCount < beforeBtnCount;
      if (scoreIncreased || dismissedReward || btnConsumed) {
        count++;
      }
      screen = after;
      if (isQuickTap && !scoreIncreased && !dismissedReward && !btnConsumed && rightBtns.isEmpty) {
        break;
      }
    }

    // Step 2: Open all unlocked Độ sôi nổi milestone chests (10, 30, 60, 100, 140).
    if (!cancelled && isDailyScreen(screen)) {
      final score = _parseDailyActivityPoints(screen);
      final milestoneAnchor = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f.contains('10 soi noi') ||
            f.contains('30 soi noi') ||
            f.contains('60 soi noi') ||
            f.contains('100 soi noi') ||
            f.contains('140 soi noi');
      }).firstOrNull;
      if (score != null && score >= 10 && milestoneAnchor != null) {
        const thresholds = [10, 30, 60, 100, 140];
        // Verified chest centers sit ABOVE the black progress bar on 1080x2340:
        // labels at y=505, bar at y=455, treasure chests at y=400 (y_label - w * 0.098).
        const ratios = [0.271, 0.415, 0.560, 0.704, 0.848];
        final chestY = (milestoneAnchor.y - w * 0.098).clamp(h * 0.14, milestoneAnchor.y - 40);
        for (var idx = 0; idx < thresholds.length && !cancelled; idx++) {
          final threshold = thresholds[idx];
          if (score < threshold) break;
          // Prefer exact OCR x if that individual milestone label wasn't merged with neighbors.
          final exactLabel = screen.where((i) {
            final f = foldVietnamese(i.text);
            return f == '$threshold soi noi';
          }).firstOrNull;
          final chestX = exactLabel != null ? exactLabel.x : w * ratios[idx];
          if (!await gameGesture(chestX, chestY)) continue;
          await Future<void>.delayed(const Duration(milliseconds: 600));
          var afterChest = await safeScan();
          if (await _cancelSpendDialogIfPresent(afterChest)) break;
          if (await _dismissGenericReward(afterChest)) {
            count++;
            await Future<void>.delayed(const Duration(milliseconds: 450));
            screen = await safeScan();
            continue;
          }
          // If a chest preview/claim modal opened with a "Nhận" button, tap it; otherwise dismiss preview.
          final modalClaim = afterChest.where((i) {
            final f = foldVietnamese(i.text);
            return f == 'nhan' && i.y > h * 0.35 && i.y < h * 0.80 && i.x > w * 0.30 && i.x < w * 0.70;
          }).firstOrNull;
          if (modalClaim != null) {
            await gameGesture(modalClaim.x, modalClaim.y);
            await Future<void>.delayed(const Duration(milliseconds: 550));
            final afterModal = await safeScan();
            await _dismissGenericReward(afterModal);
            count++;
            screen = await safeScan();
          } else if (!isDailyScreen(afterChest) ||
              afterChest.any((i) => foldVietnamese(i.text).contains('phan thuong'))) {
            // Dismiss chest preview tooltip by tapping neutral header space.
            await gameGesture(w * 0.50, h * 0.12);
            await Future<void>.delayed(const Duration(milliseconds: 350));
            screen = await safeScan();
          } else {
            screen = afterChest;
          }
        }
      }
    }

    // Step 3: Switch to "NV thành tựu" tab inside Thường Ngày and claim free achievements.
    if (!cancelled && isDailyScreen(screen)) {
      final achTab = screen.where((i) {
        final f = foldVietnamese(i.text);
        return f == 'nv thanh tuu' || f == 'thanh tuu';
      }).firstOrNull;
      final mergedTabs = achTab == null
          ? screen.where((i) {
              final f = foldVietnamese(i.text);
              return f.contains('nv hang ngay') && f.contains('thanh tuu');
            }).firstOrNull
          : null;
      final tabX = achTab?.x ??
          (mergedTabs != null ? mergedTabs.left + mergedTabs.width * 0.78 : null);
      final tabY = achTab?.y ?? mergedTabs?.y;
      if (tabX != null && tabY != null) {
        if (await gameGesture(tabX, tabY)) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
          screen = await safeScan();
          for (var step = 0; step < 8 && !cancelled; step++) {
            if (screen.isEmpty || _isEstateHome(screen)) break;
            if (await _cancelSpendDialogIfPresent(screen)) break;
            if (await _dismissGenericReward(screen)) {
              await Future<void>.delayed(const Duration(milliseconds: 450));
              screen = await safeScan();
              continue;
            }
            final stackedQuick = findStackedQuickClaim(screen);
            final rightBtns = findRightClaimButtons(screen);
            final claim = (step == 0 ? stackedQuick : null) ??
                (rightBtns.isNotEmpty ? rightBtns.first : null);
            if (claim == null) break;
            final isQuickTap = claim == stackedQuick;
            final beforeBtnCount = rightBtns.length;
            if (!await gameGesture(claim.x, claim.y)) break;
            await Future<void>.delayed(const Duration(milliseconds: 650));
            var after = await safeScan();
            if (await _cancelSpendDialogIfPresent(after)) break;
            final dismissedReward = await _dismissGenericReward(after);
            if (dismissedReward) {
              await Future<void>.delayed(const Duration(milliseconds: 450));
              after = await safeScan();
            }
            final afterBtnCount = findRightClaimButtons(after).length;
            final btnConsumed = beforeBtnCount > 0 && afterBtnCount < beforeBtnCount;
            if (dismissedReward || btnConsumed) {
              count++;
            }
            screen = after;
            if (isQuickTap && !dismissedReward && !btnConsumed && rightBtns.isEmpty) break;
          }
        }
      }
    }

    for (var back = 0; back < 3 && !cancelled; back++) {
      final beforeBack = await safeScan();
      if (_isEstateHome(beforeBack) ||
          _hasLabels(beforeBack, ['Về Phủ', 'Kinh Thành'])) {
        break;
      }
      await tapGameBack();
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }

    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Thưởng Hạn Giờ / HĐ Server / Liên Server: nhận các mốc thưởng miễn phí sẵn có.
  Future<TaskExecution> runEventRewardsClaim({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    var home = await safeScan();
    if (!_isEstateHome(home)) {
      if (!await recoverToEstate(
        tapGameBack: tapGameBack,
        closeDialog: () => tapGameBack(),
        muteNotice: (_) async => false,
      )) {
        return uncertain();
      }
      home = await safeScan();
    }

    final eventBtn = home.where((i) {
      final f = foldVietnamese(i.text);
      if (f.contains('nap dau') || f.contains('phuc loi') || f.contains('quang cao')) {
        return false;
      }
      return f == 'han gio' ||
          f.contains('thuong han gio') ||
          f.contains('hoat dong server') ||
          f.contains('su kien');
    }).firstOrNull;
    if (eventBtn == null || !await gameGesture(eventBtn.x, eventBtn.y)) {
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final opened = await safeScan();
    if (opened.isEmpty || _isEstateHome(opened)) {
      return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: 0);
    }

    for (var step = 0; step < 10 && !cancelled; step++) {
      final screen = step == 0 ? opened : await safeScan();
      if (screen.isEmpty || _isEstateHome(screen)) break;
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        continue;
      }
      final claim = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'nhan' || f == 'nhan nhanh' || f == 'nhan thuong';
      }).firstOrNull;
      if (claim == null) break;
      if (!await gameGesture(claim.x, claim.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      await _dismissGenericReward(after);
      count++;
    }

    final beforeBack = await safeScan();
    if (!_isEstateHome(beforeBack)) {
      await tapGameBack();
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Hành trang -> Ghép đạo cụ miễn phí (Thư Khiêu Chiến / Thư Mời Chiến — tuyệt đối không ghép KNB).
  Future<TaskExecution> runFreeBagCraft({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    var home = await safeScan();
    if (!_isEstateHome(home)) {
      if (!await recoverToEstate(
        tapGameBack: tapGameBack,
        closeDialog: () => tapGameBack(),
        muteNotice: (_) async => false,
      )) {
        return uncertain();
      }
      home = await safeScan();
    }

    final bagBtn = home.where((i) {
      final f = foldVietnamese(i.text);
      return f == 'dao cu' || f == 'hanh trang' || f == 'tui';
    }).firstOrNull;
    if (bagBtn == null || !await gameGesture(bagBtn.x, bagBtn.y)) {
      return uncertain();
    }
    var screen = await _waitForScreen(
      (items) =>
          _hasLabels(items, ['Danh Sách Đạo Cụ']) ||
          items.any((i) => foldVietnamese(i.text) == 'ghep'),
      timeout: const Duration(seconds: 4),
    );
    if (screen.isEmpty) screen = await safeScan();
    final craftTab = screen.where((i) {
      final f = foldVietnamese(i.text);
      return f == 'ghep' || f.contains('hop thanh') || f.contains('ghep dao cu');
    }).firstOrNull;
    if (craftTab != null) {
      await gameGesture(craftTab.x, craftTab.y);
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }

    for (var step = 0; step < 6 && !cancelled; step++) {
      screen = await safeScan();
      if (screen.isEmpty) break;
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        continue;
      }
      final freeItem = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f.contains('thu khieu chien') || f.contains('thu moi chien');
      }).firstOrNull;
      if (freeItem == null) break;
      await gameGesture(freeItem.x, freeItem.y);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      screen = await safeScan();
      if (await _cancelSpendDialogIfPresent(screen)) break;
      // Never fake-craft when Số lượng ghép is 0/0 or craftable count is 0.
      final zeroCraft = screen.any((item) {
        final f = foldVietnamese(item.text);
        return RegExp(r'so luong ghep\s*:\s*0\s*/\s*0').hasMatch(f) ||
            RegExp(r'\(\s*0\s*/\s*\d+\s*\)').hasMatch(f);
      });
      if (zeroCraft) break;
      final craftBtn = screen.where((item) {
        if (item.y < 450) return false;
        final f = foldVietnamese(item.text);
        return f == 'ghep' || f == 'hop thanh' || f == 'ghep nhanh';
      }).firstOrNull;
      if (craftBtn == null) break;
      if (!await gameGesture(craftBtn.x, craftBtn.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      final after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      if (await _dismissGenericReward(after)) {
        count++;
      } else {
        break;
      }
    }

    final beforeBack = await safeScan();
    final detailHeader = beforeBack
        .where((i) => matchesText(i.text, 'chi tiết ghép'))
        .firstOrNull;
    if (detailHeader != null) {
      final width = detailHeader.x > 300 ? detailHeader.x * 2 : 720.0;
      await gameGesture(width * 0.90, detailHeader.y);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final afterModal = await safeScan();
    if (!_isEstateHome(afterModal)) {
      await tapGameBack();
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Tăng cấp môn khách (NV Ngày: 0/10, +10 sôi nổi, 0 KNB).
  /// Chỉ nâng Môn Khách cấp thấp nhất bằng Bạc (tuyệt đối KHÔNG bấm Đề bạt hay tốn KNB).
  Future<TaskExecution> runRetainerLevelUp({
    int limit = 10,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    var home = await safeScan();
    if (!_isEstateHome(home) && !_hasLabels(home, ['Về Phủ', 'Kinh Thành'])) {
      if (!await recoverToEstate(
        tapGameBack: tapGameBack,
        closeDialog: () => tapGameBack(),
        muteNotice: (_) async => false,
      )) {
        return uncertain();
      }
      home = await safeScan();
    }

    final maxR = home.isEmpty
        ? 1080.0
        : home.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = home.isEmpty
        ? 2340.0
        : home.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final w = maxR > 500 ? maxR : 720.0;
    final h = maxY > 900 ? maxY * 1.04 : 1600.0;

    // Tap bottom-left "Môn Khách" tab (never tap mid-screen text).
    final mkTab = home.where((i) {
      final f = foldVietnamese(i.text);
      return i.y >= h * 0.88 &&
          (f == 'mon khach' || f.startsWith('mon khach '));
    }).firstOrNull;
    final tabX = mkTab != null ? mkTab.left + (mkTab.width * 0.18).clamp(24.0, 90.0) : w * 0.085;
    final tabY = mkTab?.y ?? h * 0.965;
    if (!await gameGesture(tabX, tabY)) return uncertain();
    await Future<void>.delayed(const Duration(milliseconds: 900));

    bool isRetainerList(List<GameText> items) =>
        _hasLabels(items, ['Chi tiết Môn Khách']) ||
        _hasLabels(items, ['DS Môn Khách']) ||
        items.any((i) => foldVietnamese(i.text).startsWith('mk hien tai'));

    bool isTutorialOverlay(List<GameText> items) =>
        _hasLabels(items, ['Tôi Hỏa']) ||
        _hasLabels(items, ['Tái Rèn']) ||
        _hasLabels(items, ['Thêm Kim Loại']) ||
        _hasLabels(items, ['Rèn Đúc']);

    var screen = await safeScan();
    for (var dismiss = 0; dismiss < 4 && !cancelled && isTutorialOverlay(screen); dismiss++) {
      await tapGameBack();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      screen = await safeScan();
    }
    if (!isRetainerList(screen)) {
      screen = await _waitForScreen(isRetainerList, timeout: const Duration(seconds: 4));
    }
    if (screen.isEmpty) return uncertain();

    final sw = screen.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final sh = screen.map((e) => e.y).reduce((a, b) => a > b ? a : b) * 1.04;
    final width = sw > 500 ? sw : w;
    final height = sh > 900 ? sh : h;

    List<({GameText btn, int level})> findUpgradeRows(List<GameText> items) {
      final btns = items.where((i) {
        final f = foldVietnamese(i.text);
        return i.x >= width * 0.62 &&
            i.y >= height * 0.16 &&
            i.y <= height * 0.88 &&
            (f == 'tang cap' || f == 'tang cgp' || f == 'tangcap');
      }).toList();
      final rows = <({GameText btn, int level})>[];
      for (final btn in btns) {
        // Check if this row shows "Cấp: N" nearby on the same row band.
        final cap = items.where((i) {
          if (i.y < btn.y - height * 0.085 || i.y > btn.y + height * 0.06) {
            return false;
          }
          if (i.x >= btn.x) return false;
          return RegExp(r'^c[ao]p\s*:?\s*(\d+)').hasMatch(foldVietnamese(i.text));
        }).firstOrNull;
        final lvlMatch = cap != null
            ? RegExp(r'(\d+)').firstMatch(foldVietnamese(cap.text))
            : null;
        final lvl = int.tryParse(lvlMatch?.group(1) ?? '') ?? 9999;
        // Skip rows showing "Tiêu hao: MAX" or KNB.
        final isMax = items.any((i) =>
            (i.y - btn.y).abs() <= height * 0.08 &&
            foldVietnamese(i.text).contains('tieu hao: max'));
        if (!isMax) {
          rows.add((btn: btn, level: lvl));
        }
      }
      rows.sort((a, b) => a.level.compareTo(b.level));
      return rows;
    }

    // If no low-level "Tăng cấp" button visible (all top retainers are Đề bạt or Lv >= 150),
    // try flipping the top-right sort arrow once so lowest-level retainers appear at top.
    var rows = findUpgradeRows(screen);
    if (rows.isEmpty || rows.first.level >= 150) {
      final sortAnchor = screen.where((i) {
        final f = foldVietnamese(i.text);
        return (f.contains('cot-thuoc tinh') || f.contains('thuoc tinh')) &&
            i.y < height * 0.22;
      }).firstOrNull;
      if (sortAnchor != null) {
        await gameGesture(width * 0.933, sortAnchor.y);
        await Future<void>.delayed(const Duration(milliseconds: 650));
        final flipped = await safeScan();
        if (isRetainerList(flipped)) {
          screen = flipped;
          rows = findUpgradeRows(screen);
        }
      }
    }

    // Scroll down up to 3 pages if still no Tăng cấp row visible.
    for (var page = 0; page < 3 && rows.isEmpty && !cancelled; page++) {
      await gameGesture(
        width * 0.50,
        height * 0.78,
        endX: width * 0.50,
        endY: height * 0.28,
        durationMs: 360,
        holdAtEnd: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 550));
      screen = await safeScan();
      if (!isRetainerList(screen)) break;
      rows = findUpgradeRows(screen);
    }

    // Perform up to `limit` verified level-ups (never tapping Đề bạt or spending KNB).
    var noProgressStreak = 0;
    while (count < limit && !cancelled) {
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (screen.any((i) {
        final f = foldVietnamese(i.text);
        return f.contains('ngan luong khong du') || f.contains('khong du ngan luong');
      })) {
        break;
      }
      rows = findUpgradeRows(screen);
      if (rows.isEmpty) break;
      final target = rows.first;
      final beforeLvl = target.level;
      if (!await gameGesture(target.btn.x, target.btn.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 350));
      final after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      if (!isRetainerList(after)) {
        await _dismissGenericReward(after);
        screen = await safeScan();
        if (!isRetainerList(screen)) break;
      } else {
        screen = after;
      }
      final afterRows = findUpgradeRows(screen);
      final sameRow = afterRows.where(
        (r) => (r.btn.y - target.btn.y).abs() <= height * 0.04,
      ).firstOrNull;
      final promotedToCap = sameRow == null &&
          screen.any((i) =>
              (i.y - target.btn.y).abs() <= height * 0.04 &&
              foldVietnamese(i.text) == 'de bat');
      final leveledUp = (sameRow != null &&
              beforeLvl < 9999 &&
              sameRow.level > beforeLvl) ||
          promotedToCap;
      if (leveledUp) {
        final delta = (sameRow != null && beforeLvl < 9999)
            ? (sameRow.level - beforeLvl).clamp(1, limit - count)
            : 1;
        count += delta;
        noProgressStreak = 0;
      } else {
        noProgressStreak++;
        if (noProgressStreak >= 2) break;
      }
    }

    // Exit cleanly back to Phủ Trạch.
    for (var back = 0; back < 3 && !cancelled; back++) {
      final cur = await safeScan();
      if (_isEstateHome(cur)) break;
      if (_hasLabels(cur, ['Phủ Trạch', 'Môn Khách'])) {
        await tapRecognizedText(cur, 'Phủ Trạch');
      } else {
        await tapGameBack();
      }
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }

    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Vượt ải (NV Ngày: 0/16, +10 sôi nổi, 0 KNB).
  /// Đánh tối đa [limit] lượt Tuần Tra an toàn (tự dừng ngay khi thiếu binh lính hoặc gặp Boss).
  Future<TaskExecution> runCampaignStages({
    int limit = 16,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    var home = await safeScan();
    if (!_isEstateHome(home) && !_hasLabels(home, ['Về Phủ', 'Kinh Thành'])) {
      if (!await recoverToEstate(
        tapGameBack: tapGameBack,
        closeDialog: () => tapGameBack(),
        muteNotice: (_) async => false,
      )) {
        return uncertain();
      }
      home = await safeScan();
    }

    final maxR = home.isEmpty
        ? 1080.0
        : home.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = home.isEmpty
        ? 2340.0
        : home.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final w = maxR > 500 ? maxR : 720.0;
    final h = maxY > 900 ? maxY * 1.04 : 1600.0;

    // Tap bottom-bar "Ải" tab (~52% W, 96.5% H).
    final aiTab = home.where((i) {
      final f = foldVietnamese(i.text);
      return i.y >= h * 0.88 &&
          i.x >= w * 0.42 &&
          i.x <= w * 0.65 &&
          (f == 'ai' || f == '4i');
    }).firstOrNull;
    final tabX = aiTab?.x ?? w * 0.54;
    final tabY = aiTab?.y ?? h * 0.965;
    if (!await gameGesture(tabX, tabY)) return uncertain();
    await Future<void>.delayed(const Duration(milliseconds: 950));

    double? parseCompact(String raw) {
      final clean = raw.trim().toLowerCase().replaceAll(',', '.');
      final m = RegExp(r'^(\d+(?:\.\d+)?)\s*([kmbt])?$').firstMatch(clean);
      if (m == null) return null;
      final base = double.tryParse(m.group(1)!) ?? 0;
      return switch (m.group(2)) {
        'k' => base * 1e3,
        'm' => base * 1e6,
        'b' => base * 1e9,
        't' => base * 1e12,
        _ => base,
      };
    }

    ({double have, double need})? parseSoldierPair(List<GameText> items) {
      for (final item in items) {
        // Restrict to the bottom-right soldier band so stage counters like "1/5" never abort.
        if (item.x < w * 0.55 || item.y < h * 0.65 || item.y > h * 0.95) {
          continue;
        }
        final f = foldVietnamese(item.text);
        if (f.contains('chinh tich')) continue;
        final m = RegExp(r'(\d+(?:[.,]\d+)?\s*[kmbt]?)\s*/\s*(\d+(?:[.,]\d+)?\s*[kmbt]?)')
            .firstMatch(f);
        if (m == null) continue;
        final rawHave = m.group(1)!;
        final rawNeed = m.group(2)!;
        final hasUnit = RegExp(r'[kmbt]\s*$').hasMatch(rawHave) ||
            RegExp(r'[kmbt]\s*$').hasMatch(rawNeed);
        final have = parseCompact(rawHave);
        final need = parseCompact(rawNeed);
        if (have != null && need != null && need > 0 && (hasUnit || need >= 50)) {
          return (have: have, need: need);
        }
      }
      return null;
    }

    GameText? findPatrolBtn(List<GameText> items) => items.where((i) {
          final f = foldVietnamese(i.text);
          return i.x >= w * 0.55 &&
              i.y >= h * 0.55 &&
              i.y <= h * 0.88 &&
              (f == 'tuan tra' ||
                  f == 'tuantra' ||
                  f == 'tien cong' ||
                  f == 'danh');
        }).firstOrNull;

    bool isCampaignScreen(List<GameText> items) =>
        findPatrolBtn(items) != null ||
        _hasLabels(items, ['Đấu Nhanh']) ||
        items.any((i) => foldVietnamese(i.text).contains('ton that linh'));

    bool isBossOrStopScreen(List<GameText> items) =>
        items.any((i) {
          final f = foldVietnamese(i.text);
          return f.contains('binh linh khong du') ||
              f.contains('chien bai') ||
              f.contains('that bai') ||
              f == 'xuat chien' ||
              f == 'khieu chien';
        });

    var screen = await _waitForScreen(
      (items) => isCampaignScreen(items) || isBossOrStopScreen(items),
      timeout: const Duration(seconds: 5),
    );
    if (screen.isEmpty) return uncertain();

    String? enemyBanner(List<GameText> items) => items
        .where((i) => foldVietnamese(i.text).contains('binh linh:'))
        .map((i) => foldVietnamese(i.text))
        .firstOrNull;

    var stuckStreak = 0;
    while (count < limit && !cancelled) {
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (isBossOrStopScreen(screen)) break;

      final pair = parseSoldierPair(screen);
      if (pair != null && pair.have < pair.need * 1.05) {
        // Not enough soldiers to safely continue without draining to zero.
        break;
      }

      final patrol = findPatrolBtn(screen);
      if (patrol == null) {
        // Dismiss any lingering reward/victory overlay.
        final dismissed = await _dismissGenericReward(screen);
        if (dismissed) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          screen = await safeScan();
          continue;
        }
        break;
      }

      final beforeEnemy = enemyBanner(screen);
      final beforeHave = pair?.have;
      if (!await gameGesture(patrol.x, patrol.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 1100));

      var progressed = false;
      for (var wait = 0; wait < 5 && !cancelled; wait++) {
        final cur = await safeScan();
        if (cur.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        if (await _cancelSpendDialogIfPresent(cur)) {
          screen = cur;
          break;
        }
        if (isBossOrStopScreen(cur)) {
          screen = cur;
          break;
        }
        if (await _dismissGenericReward(cur)) {
          await Future<void>.delayed(const Duration(milliseconds: 550));
          progressed = true;
          screen = await safeScan();
          break;
        } else if (cur.any((i) {
          final f = foldVietnamese(i.text);
          return f.contains('thang loi') ||
              f.contains('nhap tiep tuc') ||
              f.contains('nhan duoc');
        })) {
          await gameGesture(w * 0.50, h * 0.45);
          await Future<void>.delayed(const Duration(milliseconds: 550));
          progressed = true;
          screen = await safeScan();
          break;
        }
        if (findPatrolBtn(cur) != null) {
          final afterEnemy = enemyBanner(cur);
          final afterPair = parseSoldierPair(cur);
          if ((beforeEnemy != null && afterEnemy != null && afterEnemy != beforeEnemy) ||
              (beforeHave != null && afterPair != null && afterPair.have < beforeHave)) {
            progressed = true;
          }
          screen = cur;
          break;
        }
        // Still animating battle: tap center once to fast-skip if possible.
        await gameGesture(w * 0.50, h * 0.50);
        await Future<void>.delayed(const Duration(milliseconds: 650));
      }

      if (progressed) {
        count++;
        stuckStreak = 0;
      } else {
        stuckStreak++;
        if (stuckStreak >= 2) break;
      }
    }

    // Return cleanly to Phủ Trạch.
    for (var back = 0; back < 3 && !cancelled; back++) {
      final cur = await safeScan();
      if (_isEstateHome(cur)) break;
      if (_hasLabels(cur, ['Phủ Trạch', 'Kinh Thành'])) {
        await tapRecognizedText(cur, 'Phủ Trạch');
      } else {
        await tapGameBack();
      }
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }

    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  /// Xử lý nội các (Kinh Thành -> Nội Các, 0 KNB an toàn):
  /// Nhận thưởng / xử lý / phái / hoàn thành các chính sự miễn phí trong Nội Các.
  Future<TaskExecution> runCabinetAffairs({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask(
      'Nội Các',
      aliases: const ['Nội các', 'Noi Cac'],
    )) {
      return uncertain();
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));

    String cabinetSig(List<GameText> items) =>
        items.map((e) => foldVietnamese(e.text)).join('|');

    var noOpStreak = 0;
    for (var step = 0; step < 12 && !cancelled; step++) {
      final screen = await safeScan();
      if (screen.isEmpty) break;
      if (_isEstateHome(screen) || _hasLabels(screen, ['Về Phủ', 'Kinh Thành'])) {
        break;
      }
      if (await _cancelSpendDialogIfPresent(screen)) break;
      if (await _dismissGenericReward(screen)) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        continue;
      }
      final actionBtns = screen.where((item) {
        final f = foldVietnamese(item.text);
        return f == 'nhan nhanh' ||
            f == 'nhan thuong' ||
            f == 'nhan' ||
            f == 'hoan thanh' ||
            f == 'xu ly' ||
            f == 'phai nhanh' ||
            f == 'phai';
      }).toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      if (actionBtns.isEmpty) break;
      final btn = actionBtns.first;
      final beforeSig = cabinetSig(screen);
      if (!await gameGesture(btn.x, btn.y)) break;
      await Future<void>.delayed(const Duration(milliseconds: 650));
      var after = await safeScan();
      if (await _cancelSpendDialogIfPresent(after)) break;
      final dismissedReward = await _dismissGenericReward(after);
      if (dismissedReward) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        after = await safeScan();
      }
      final afterSig = cabinetSig(after);
      final changed = dismissedReward || (afterSig.isNotEmpty && afterSig != beforeSig);
      if (changed) {
        count++;
        noOpStreak = 0;
      } else {
        noOpStreak++;
        if (noOpStreak >= 2) break;
      }
    }

    if (!await _returnFromCityTask(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  Future<bool> gameGesture(
    double x,
    double y, {
    double? endX,
    double? endY,
    int? durationMs,
    bool holdAtEnd = false,
  }) async {
    if (cancelled) return false;
    try {
      final completed = await channel.invokeMethod<bool>('gameGesture', {
        'x': x,
        'y': y,
        'endX': ?endX,
        'endY': ?endY,
        'durationMs': ?durationMs,
        if (holdAtEnd) 'holdAtEnd': true,
      }).timeout(const Duration(seconds: 5));
      return !cancelled && completed == true;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }
}
