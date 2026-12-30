import 'dart:async';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'account_profile.dart';
import 'auto_scheduler.dart';
import 'game_engine.dart';
import 'game_image_matcher.dart';

extension GameVision on GameEngine {
  Future<Uint8List?> capture() async {
    for (var attempt = 0; attempt < 8 && !cancelled; attempt++) {
      try {
        return await GameEngine.channel
            .invokeMethod<Uint8List>('captureGame')
            .timeout(const Duration(seconds: 15));
      } on PlatformException catch (error) {
        if ((error.code != 'CAPTURE_FAILED' && error.code != 'NOT_READY') ||
            attempt == 7) {
          return null;
        }
        await Future<void>.delayed(const Duration(milliseconds: 550));
      } on TimeoutException {
        return null;
      }
    }
    return null;
  }

  Future<bool> tapGameLoginChoice(List<GameText> labels) async {
    final facebook = labels.where(
      (label) => isLoginProvider(label, 'facebook'),
    );
    final google = labels.where(
      (label) => isLoginProvider(label, 'google'),
    );
    // Allow tapping cyan-verified directGameBtn when Facebook + "đăng nhập tài khoản"
    // are present even if OCR missed the Google row below.
    if (facebook.length == 1 && google.isEmpty) {
      final fbBtn = facebook.single;
      final directGameBtn = labels.where((label) {
        final f = foldVietnamese(label.text);
        return f.contains('dang nhap tai khoan') && label.y < fbBtn.y;
      }).toList();
      if (directGameBtn.length == 1) {
        final gameBtn = directGameBtn.single;
        final spacing = fbBtn.y - gameBtn.y;
        if (spacing > 0) {
          loginIssue = 'Không chụp được hộp chọn để kiểm tra nút xanh.';
          final bytes = await capture();
          final screen = bytes == null ? null : img.decodeImage(bytes);
          if (screen == null || cancelled) {
            if (!cancelled) {
              return gameGesture(gameBtn.x, gameBtn.y);
            }
            return false;
          }
          final centerX = fbBtn.x;
          final centerY = gameBtn.y;
          var cyan = 0;
          var outOfBounds = false;
          for (final dy in [-0.23, 0.23]) {
            for (final dx in [-1.8, -1.5, -1.2, -0.9, -0.6]) {
              final x = (centerX + dx * spacing).round();
              final y = (centerY + dy * spacing).round();
              if (x < 0 || y < 0 || x >= screen.width || y >= screen.height) {
                outOfBounds = true;
                break;
              }
              if (_isCyanLoginButton(screen.getPixel(x, y))) {
                cyan++;
              }
            }
            if (outOfBounds) break;
          }
          if (!outOfBounds && cyan >= 7) {
            loginIssue = 'Đã nhận diện nút xanh. Android chưa xác nhận thao tác chạm.';
            return gameGesture(centerX - 0.9 * spacing, centerY);
          }
          // Secondary cyan verification directly around the OCR label box.
          var localCyan = 0;
          final sampleSpan = (gameBtn.width > 0 ? gameBtn.width * 0.4 : spacing * 0.6);
          for (final dy in [-0.20, 0.20]) {
            for (final dx in [-0.8, -0.4, 0.0, 0.4, 0.8]) {
              final x = (gameBtn.x + dx * sampleSpan)
                  .round()
                  .clamp(0, screen.width - 1);
              final y = (gameBtn.y + dy * spacing)
                  .round()
                  .clamp(0, screen.height - 1);
              if (_isCyanLoginButton(screen.getPixel(x, y))) {
                localCyan++;
              }
            }
          }
          if (localCyan >= 6) {
            loginIssue = 'Đã nhận diện nút xanh. Android chưa xác nhận thao tác chạm.';
            return gameGesture(gameBtn.x, gameBtn.y);
          }
          loginIssue = 'Nút đăng nhập game chỉ khớp màu xanh ở $cyan/10 điểm.';
          return false;
        }
      }
    }
    if (facebook.length > 1 || google.length != 1) {
      loginIssue = 'Hộp chọn đăng nhập có ${facebook.length} nhãn Facebook '
          'và ${google.length} nhãn Google.';
      return false;
    }
    final googleButton = google.single;
    final facebookButton = facebook.singleOrNull;
    final directGameBtn = labels.where((label) {
      final f = foldVietnamese(label.text);
      return f.contains('dang nhap tai khoan') &&
          label.y < (facebookButton?.y ?? googleButton.y);
    }).toList();

    loginIssue = 'Không chụp được hộp chọn để kiểm tra nút xanh.';
    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);
    if (screen == null || cancelled) {
      // OCR/geometric fallback only when screenshot capture is unavailable (e.g. Android rate-limit).
      if (!cancelled && facebookButton != null) {
        final spacing = googleButton.y - facebookButton.y;
        if (spacing > 0) {
          if (directGameBtn.length == 1 &&
              (facebookButton.y - directGameBtn.single.y - spacing).abs() <=
                  spacing * 0.55) {
            return gameGesture(directGameBtn.single.x, directGameBtn.single.y);
          }
          return gameGesture(facebookButton.x, googleButton.y - 2 * spacing);
        }
      }
      return false;
    }

    // On the picker, adjacent buttons are spaced about 14% of the screen width.
    final spacing = facebookButton == null
        ? screen.width * 0.14
        : googleButton.y - facebookButton.y;
    if (spacing <= 0) {
      loginIssue = 'Thứ tự hai nút Facebook và Google không khớp.';
      return false;
    }
    final centerX = facebookButton?.x ?? googleButton.x;
    final centerY = googleButton.y - 2 * spacing;

    // The "Lần trước" badge can obscure the account label on the right.
    // Verify the left side of the cyan button away from the badge.
    loginIssue = 'Vùng kiểm tra nút xanh nằm ngoài ảnh chụp.';
    var cyan = 0;
    var blue = 0;
    var white = 0;
    for (final dy in [-0.23, 0.23]) {
      for (final dx in [-1.8, -1.5, -1.2, -0.9, -0.6]) {
        final x = (centerX + dx * spacing).round();
        final y = (centerY + dy * spacing).round();
        if (x < 0 || y < 0 || x >= screen.width || y >= screen.height) {
          return false;
        }
        final pixel = screen.getPixel(x, y);
        if (_isCyanLoginButton(pixel)) {
          cyan++;
        }
        if (facebookButton == null) {
          final blueY = (y + spacing).round();
          final whiteY = (y + 2 * spacing).round();
          if (whiteY >= screen.height) return false;
          final middle = screen.getPixel(x, blueY);
          if (middle.r <= 105 && middle.g >= 75 && middle.g <= 155 &&
              middle.b >= 175 && middle.b - middle.g >= 45) {
            blue++;
          }
          final bottom = screen.getPixel(x, whiteY);
          if (bottom.r >= 230 && bottom.g >= 230 && bottom.b >= 230) {
            white++;
          }
        }
      }
    }

    if (facebookButton == null && (blue < 7 || white < 7)) {
      loginIssue = 'Chỉ đọc được Google. Màu hàng Facebook khớp $blue/10 '
          'và hàng Google khớp $white/10 điểm.';
      return false;
    }
    if (cyan < 7) {
      loginIssue = 'Nút đăng nhập game chỉ khớp màu xanh ở $cyan/10 điểm.';
      return false;
    }
    loginIssue = 'Đã nhận diện nút xanh. Android chưa xác nhận thao tác chạm.';
    return gameGesture(centerX - 0.9 * spacing, centerY);
  }

  bool _isCyanLoginButton(img.Pixel pixel) =>
      pixel.r >= 45 && pixel.r <= 125 &&
      pixel.g >= 130 && pixel.g <= 195 && pixel.b >= 160 &&
      pixel.b - pixel.g >= 12 && pixel.b - pixel.g <= 65;

  Future<TaskOutcome> loginRecognizedProfile(AccountProfile profile) {
    return loginSavedProfile(
      profile,
      tapAvatar: tapEstateAvatar,
      tapGameLoginButton: tapGameLoginChoice,
      closePlayerSettings: () => tapImage(
        'assets/game_vision/dialog_close.png',
        referenceScreenWidth: 720,
        searchRegion: const Rect.fromLTRB(0.75, 0.14, 0.99, 0.38),
        threshold: 0.88,
        minimumSeparation: 0.015,
      ),
      tapGameBack: tapGameBack,
      tapSavedAccountsArrow: tapSavedAccountsArrow,
      muteEstateNotice: muteEstateNotice,
      recoverEstateVisually: recoverEstateVisually,
      tapEntryAccountSwitchVisually: tapEntryAccountSwitchVisually,
      tapVerifiedVisualSubmit: tapVerifiedVisualSubmit,
      recoverToEstate: () => recoverToEstate(
        tapGameBack: tapGameBack,
        closeDialog: closeModalDialog,
        muteNotice: muteEstateNotice,
      ),
      preferQuickBackExit: true,
    );
  }

  Future<bool> tapEntryAccountSwitchVisually() async {
    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);
    if (screen == null || cancelled) return false;
    double share(Rect region, bool Function(img.Pixel) matches) {
      var count = 0;
      const samples = 16;
      for (var row = 0; row < samples; row++) {
        for (var col = 0; col < samples; col++) {
          final x = region.left + region.width * (col + 0.5) / samples;
          final y = region.top + region.height * (row + 0.5) / samples;
          if (matches(_at(screen, x, y))) count++;
        }
      }
      return count / (samples * samples);
    }
    bool cream(img.Pixel p) => p.r > 160 && p.g > 130 &&
        p.r >= p.g && p.g > p.b + 12;
    bool gold(img.Pixel p) => p.r > 170 && p.g > 105 &&
        p.r > p.b + 55 && p.g > p.b + 25;
    bool brown(img.Pixel p) => p.r < 155 && p.g < 100 &&
        p.r > p.g + 12 && p.g > p.b + 5;
    final serverBar = share(const Rect.fromLTRB(0.35, 0.665, 0.665, 0.697), cream);
    final enter = share(const Rect.fromLTRB(0.34, 0.728, 0.66, 0.759), brown);
    final switchLink = share(const Rect.fromLTRB(0.012, 0.846, 0.205, 0.868), gold);
    final supportLink = share(const Rect.fromLTRB(0.795, 0.846, 0.992, 0.868), gold);
    if (serverBar < 0.55 || enter < 0.42 ||
        switchLink < 0.14 || supportLink < 0.14) {
      return false;
    }
    return gameGesture(screen.width * 0.105, screen.height * 0.857);
  }

  Future<bool> tapEstateAvatar() async {
    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);
    final attempt = avatarTapAttempt++;
    if (attempt == 0 &&
        screen != null &&
        await tapImageInScreen(
          screen,
          'assets/game_vision/profile_avatar.png',
          referenceScreenWidth: 720,
          searchRegion: const Rect.fromLTRB(0, 0.04, 0.26, 0.25),
        )) {
      return true;
    }
    const offsets = <({double xFrac, double yOffsetFrac})>[
      (xFrac: 0.095, yOffsetFrac: 0.12),
      (xFrac: 0.105, yOffsetFrac: 0.085),
      (xFrac: 0.085, yOffsetFrac: 0.095),
    ];
    final choice = offsets[attempt % offsets.length];
    final exitMatch = screen == null ? null : await _estateExit(screen);
    if (exitMatch != null) {
      final width = exitMatch.x / 0.923;
      return gameGesture(
        choice.xFrac * width,
        exitMatch.y + choice.yOffsetFrac * width,
      );
    }

    final labels = await scan();
    if (labels.any((item) => matchesText(item.text, 'thông báo')) ||
        labels.any((item) => matchesText(item.text, 'về phủ'))) {
      return false;
    }
    final exit = labels.where(
      (item) => matchesText(item.text, 'xuất phủ'),
    ).singleOrNull;
    if (exit != null &&
        labels.any((item) =>
            containsText(item.text, 'phủ trạch') && item.y > 2 * exit.y)) {
      // The avatar sits on the left beneath the same header as Xuất Phủ.
      return gameGesture(
        choice.xFrac * exit.right,
        exit.y + choice.yOffsetFrac * exit.right,
      );
    }

    // OCR fallback when Xuất Phủ is missed: derive screen geometry from
    // Thể Lực / Phẩm header cues or the bottom footer (Môn Khách + Phủ Trạch).
    final hasPhuTrach = labels.any((i) => containsText(i.text, 'phủ trạch'));
    final hasMonKhach = labels.any((i) => containsText(i.text, 'môn khách'));
    if (labels.isEmpty || !hasPhuTrach) return false;

    final maxR = labels.map((e) => e.right).reduce((a, b) => a > b ? a : b);
    final maxY = labels.map((e) => e.y).reduce((a, b) => a > b ? a : b);
    final width = screen != null
        ? screen.width.toDouble()
        : (maxR > 480 ? maxR : 720.0);
    final height = screen != null
        ? screen.height.toDouble()
        : (maxY > 900 ? maxY * 1.04 : width * 2.16);

    final headerAnchor = labels.where((i) {
      if (i.y > height * 0.25) return false;
      final f = foldVietnamese(i.text);
      return f.contains('the luc') ||
          f.contains('pham') ||
          f.contains('vuong');
    }).firstOrNull;
    if (headerAnchor != null) {
      final tapX = (choice.xFrac * width).clamp(width * 0.08, width * 0.115);
      final tapY = headerAnchor.y.clamp(height * 0.06, height * 0.20);
      return gameGesture(tapX, tapY);
    }
    if (hasMonKhach) {
      final tapX = (choice.xFrac * width).clamp(width * 0.08, width * 0.115);
      final tapY = height * 0.085 + choice.yOffsetFrac * width;
      return gameGesture(tapX, tapY);
    }
    return false;
  }

  static final Map<String, img.Image> _templateCache = {};

  Future<img.Image?> _loadTemplate(String assetPath) async {
    final cached = _templateCache[assetPath];
    if (cached != null) return cached;
    final template = await rootBundle.load(assetPath);
    final decoded = img.decodeImage(
      template.buffer.asUint8List(template.offsetInBytes, template.lengthInBytes),
    );
    if (decoded != null) {
      _templateCache[assetPath] = decoded;
    }
    return decoded;
  }

  Future<ImageMatch?> _findEstateImage(
    img.Image screen, String asset, Rect region,
  ) async {
    final template = await _loadTemplate('assets/game_vision/$asset.png');
    if (template == null) return null;
    return GameImageMatcher.findInImage(
      screen,
      template,
      referenceScreenWidth: 720,
      searchRegion: region,
      threshold: 0.90,
      minimumSeparation: 0.012,
    );
  }

  Future<ImageMatch?> _estateExit(img.Image screen) async {
    final exit = await _findEstateImage(
      screen, 'estate_exit', const Rect.fromLTRB(0.76, 0.02, 1, 0.16),
    );
    if (exit != null && await _findEstateImage(
      screen, 'estate_tab', const Rect.fromLTRB(0.10, 0.88, 0.38, 1),
    ) != null) {
      return exit;
    }
    if (!_hasEstateColors(screen)) return null;
    return ImageMatch(screen.width * 0.923, screen.height * 0.085, 1);
  }

  img.Pixel _at(img.Image screen, double x, double y) =>
      screen.getPixel((x * screen.width).floor(), (y * screen.height).floor());

  bool _hasEstateColors(img.Image screen) {
    final gold = [0.88, 0.90, 0.94, 0.97].where((x) {
      final p = _at(screen, x, 0.078);
      return p.r > 145 && p.r - p.g > 15 && p.g - p.b > 35;
    }).length;
    final sky = [0.23, 0.35, 0.45, 0.55, 0.65, 0.75].where((x) {
      return const [0.36, 0.38, 0.40, 0.41].any((y) {
        final p = _at(screen, x, y);
        return p.b > 150 && p.b - p.r >= 12 && p.g > 120;
      });
    }).length;
    final estateTab = [0.165, 0.18, 0.235, 0.285].where((x) {
      final p = _at(screen, x, 0.95);
      return p.r > 65 && p.r - p.g >= 20 && p.r - p.b >= 24;
    }).length;
    return gold >= 3 && sky >= 4 && estateTab >= 3;
  }

  bool _isDimmedOrEstateLike(img.Image screen) {
    var totalLum = 0.0;
    var count = 0;
    for (final y in const [0.20, 0.36, 0.50, 0.65, 0.80]) {
      for (final x in const [0.20, 0.35, 0.50, 0.65, 0.80]) {
        final p = _at(screen, x, y);
        totalLum += (p.r + p.g + p.b) / 3.0;
        count++;
      }
    }
    final avgLum = count > 0 ? totalLum / count : 255.0;
    if (avgLum <= 85.0) return true;
    final gold = [0.88, 0.90, 0.94, 0.97].where((x) {
      final p = _at(screen, x, 0.078);
      return p.r > 120 && p.r - p.g > 12 && p.g - p.b > 25;
    }).length;
    final estateTab = [0.165, 0.18, 0.235, 0.285].where((x) {
      final p = _at(screen, x, 0.95);
      return p.r > 55 && p.r - p.g >= 15 && p.r - p.b >= 18;
    }).length;
    return gold >= 2 && estateTab >= 2;
  }

  bool _hasNoticeColors(img.Image screen) {
    bool cream(img.Pixel p) => p.r > 185 && p.g > 145 &&
        p.r > p.b && p.g - p.b > 20;
    final banner = [0.36, 0.40, 0.61, 0.63].where(
      (x) => cream(_at(screen, x, 0.192)),
    ).length;
    final diamond = [0.90, 0.92, 0.94].where(
      (x) => cream(_at(screen, x, 0.225)),
    ).length;
    final cross = _at(screen, 0.93, 0.234);
    final panel = [0.06, 0.94].every((x) {
      final p = _at(screen, x, 0.75);
      return p.r - p.g > 25 && p.r - p.b > 20 && p.r < 155;
    });
    return banner >= 3 && diamond >= 2 && panel &&
        cross.r - cross.g > 45 && cross.r - cross.b > 55;
  }

  Future<bool> recoverEstateVisually() async {
    var closedNotice = false;
    for (var attempt = 0; attempt < 4 && !cancelled; attempt++) {
      final bytes = await capture();
      if (bytes == null) return false;
      final frame = img.decodeImage(bytes);
      if (frame == null) return false;
      final noticeByColor = _hasNoticeColors(frame);
      final title = await _findEstateImage(
        frame, 'estate_notice_title', const Rect.fromLTRB(0.28, 0.11, 0.72, 0.28),
      );
      if (title == null && !noticeByColor) {
        if (await _estateExit(frame) != null) {
          loginIssue = null;
          return true;
        }
        loginIssue = closedNotice
            ? 'Đã đóng Thông Báo nhưng chưa xác nhận được giao diện Phủ trạch.'
            : 'Chưa xác nhận được giao diện Phủ trạch.';
        if (!closedNotice && !_isDimmedOrEstateLike(frame)) {
          return false;
        }
        if (attempt + 1 < 4) {
          // Tap empty blue sky (below row-2 event icons) to clear dark overlay over Phủ Trạch.
          if (!await gameGesture(frame.width * 0.55, frame.height * 0.37)) {
            return false;
          }
          await Future<void>.delayed(const Duration(milliseconds: 650));
          continue;
        }
        return false;
      }
      final close = await _findEstateImage(
        frame, 'estate_notice_close', const Rect.fromLTRB(0.80, 0.14, 1, 0.34),
      ) ?? (noticeByColor
          ? ImageMatch(frame.width * 0.925, frame.height * 0.234, 1)
          : null);
      loginIssue = 'Đã thấy hộp Thông Báo nhưng chưa xác nhận được nút đóng.';
      if (close == null) return false;
      // Best-effort mute checkbox; never abort closing the notice if verification fails.
      await _ensureChecked(
        frame.width * 0.60, frame.height * 0.864, frame.width * 0.035,
      );
      if (cancelled) return false;
      loginIssue = 'Đã thấy hộp Thông Báo nhưng chưa đóng được hộp Thông Báo.';
      if (!await gameGesture(close.x, close.y)) return false;
      closedNotice = true;
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    return false;
  }

  Future<bool> tapVerifiedVisualSubmit(GameText username) async {
    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);
    if (screen == null || cancelled) return false;
    var arrow = _findLoginFormArrow(screen);
    if (arrow == null) {
      final template = await _loadTemplate('assets/game_vision/saved_accounts_arrow.png');
      final match = template == null
          ? null
          : GameImageMatcher.findInImage(
              screen,
              template,
              referenceScreenWidth: 720,
              searchRegion: const Rect.fromLTRB(0.66, 0.33, 0.88, 0.56),
              minimumSeparation: 0.015,
            );
      if (match != null) {
        arrow = (x: match.x, y: match.y);
      }
    }
    if (arrow == null ||
        (username.y - arrow.y).abs() > 0.025 * screen.width ||
        username.x < 0.24 * screen.width || username.x >= arrow.x) {
      return false;
    }
    final offset = (0.035 * screen.width).round();
    for (final dyFrac in const [0.47, 0.45, 0.48, 0.43, 0.50, 0.41, 0.39, 0.38]) {
      final y = (arrow.y + dyFrac * screen.width).round();
      if (y - offset < 0 || y + offset >= screen.height) continue;
      final cyan = [y - offset, y + offset].every((row) =>
          [0.28, 0.36, 0.65, 0.73].every((fraction) =>
              _isCyanLoginButton(
                screen.getPixel((screen.width * fraction).round(), row),
              )));
      if (cyan) {
        return gameGesture(screen.width / 2, y.toDouble());
      }
    }
    return false;
  }

  Future<bool> tapSavedAccountsArrow(List<GameText> labels) async {
    final title = labels.where((item) {
      final f = foldVietnamese(item.text);
      return matchesText(item.text, 'đăng nhập tài khoản game') ||
          f == 'game account login' ||
          f == 'account login' ||
          f == 'game login';
    }).singleOrNull;
    final recovery = labels.where((item) {
      final f = foldVietnamese(item.text);
      return containsText(item.text, 'quên mật khẩu') ||
          f.contains('forgot password') ||
          f.contains('forget password') ||
          f.contains('forgot pass');
    }).singleOrNull;
    final isMergedRecovery = recovery != null &&
        (containsText(recovery.text, 'đăng ký') ||
            foldVietnamese(recovery.text).contains('sign up') ||
            foldVietnamese(recovery.text).contains('register'));
    if (title != null && recovery != null &&
        ((!isMergedRecovery && recovery.x <= title.x) ||
            (isMergedRecovery && recovery.right <= title.x) ||
            recovery.y <= title.y)) {
      return false;
    }
    final template = await _loadTemplate('assets/game_vision/saved_accounts_arrow.png');
    if (recovery == null) {
      loginIssue = 'Không lấy được ảnh để kiểm tra mũi tên.';
    }
    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);
    if (screen == null || cancelled) return false;

    final arrow = template == null
        ? null
        : GameImageMatcher.findInImage(
            screen,
            template,
            referenceScreenWidth: 720,
            searchRegion: const Rect.fromLTRB(0.66, 0.33, 0.88, 0.56),
            minimumSeparation: 0.015,
          );
    if (recovery == null) {
      // Confirm the form layout on the same frame as the arrow, even if OCR
      // missed both labels. The cyan submit button is well below the arrow.
      loginIssue = 'Ảnh chụp không khớp mẫu mũi tên.';
      final target = arrow == null
          ? _findLoginFormArrow(screen)
          : (x: arrow.x, y: arrow.y);
      if (target == null) return false;
      loginIssue = 'Đã thấy mũi tên, chưa xác nhận được nút Đăng nhập màu xanh.';
      final cyan = const [0.47, 0.45, 0.43, 0.48, 0.41].any((dyFrac) {
        final y = (target.y + screen.width * dyFrac).round();
        if (y < 0 || y >= screen.height) return false;
        return [0.28, 0.36, 0.65, 0.73].every((fraction) =>
            _isCyanLoginButton(
              screen.getPixel((screen.width * fraction).round(), y),
            ));
      });
      if (!cyan) return false;
      loginIssue = 'Đã xác nhận mũi tên và nút xanh, Android chưa xác nhận thao tác chạm.';
      return gameGesture(target.x, target.y);
    }
    if (arrow != null) return gameGesture(arrow.x, arrow.y);

    if (title == null) {
      loginIssue = 'OCR đã thấy Quên mật khẩu. '
          'Chưa xác nhận được mũi tên trong ô tài khoản.';
      return false;
    }
    // The username field lies between the title and recovery link.
    final x = isMergedRecovery
        ? title.x + 0.75 * (recovery.right - title.x)
        : title.x + 1.32 * (recovery.x - title.x);
    final y = title.y + 0.46 * (recovery.y - title.y);
    return gameGesture(x, y);
  }

  ({double x, double y})? _findLoginFormArrow(img.Image screen) {
    // The arrow sits at the right edge of the username field in the
    // centered login dialog. Look for its downward V on a white background
    // across a horizontal band (0.70..0.82 * W, step 2) to cover 720p/1080p+.
    final scale = screen.width / 572;
    final arm = (6 * scale).round();
    if (arm < 3) return null;
    bool gray(int px, int py) {
      if (px < 0 || py < 0 || px >= screen.width || py >= screen.height) {
        return false;
      }
      final pixel = screen.getPixel(px, py);
      return pixel.r >= 75 && pixel.r <= 180 &&
          (pixel.r - pixel.g).abs() <= 28 &&
          (pixel.g - pixel.b).abs() <= 28;
    }

    final minX = (screen.width * 0.70).round();
    final maxX = (screen.width * 0.82).round();
    final top = (screen.height * 0.38).round();
    final bottom = (screen.height * 0.49).round();

    var sumX = 0.0;
    var count = 0;
    int? firstX;
    int? firstY;
    for (var y = top; y <= bottom; y++) {
      for (var x = minX; x <= maxX; x += 2) {
        if (x - 2 * arm < 0 || x + 2 * arm >= screen.width) continue;
        if (!gray(x - arm, y) || !gray(x + arm, y) || !gray(x, y + arm)) {
          continue;
        }
        final surround = [x - 2 * arm, x + 2 * arm].every((px) {
          final pixel = screen.getPixel(px, y);
          return pixel.r >= 235 && pixel.g >= 235 && pixel.b >= 235;
        });
        if (!surround || gray(x, y)) continue;
        if (firstY != null &&
            ((y - firstY).abs() > 2 * arm || (x - firstX!).abs() > 2 * arm)) {
          return null;
        }
        firstX ??= x;
        firstY ??= y;
        sumX += x;
        count++;
      }
    }
    return count == 0 || firstY == null
        ? null
        : (x: sumX / count, y: firstY + arm / 2);
  }

  Future<bool?> exileReadyBadge() async {
    final template = await _loadTemplate('assets/game_vision/exile_ready.png');
    if (template == null) return null;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);
    if (screen == null || cancelled) return null;
    return GameImageMatcher.findInImage(
      screen,
      template,
      referenceScreenWidth: 720,
      searchRegion: const Rect.fromLTRB(0.86, 0.65, 0.99, 0.83),
      minimumSeparation: 0.015,
    ) != null;
  }

  Future<bool> ensureQuickEducation(GameText label) =>
      _ensureChecked(label.right + 1.2 * label.height, label.y, label.height);

  Future<bool> muteEstateNotice(GameText label) =>
      _ensureChecked(2 * label.x - label.right - 0.85 * label.height,
          label.y, label.height);

  Future<bool> _ensureChecked(double x, double y, double labelHeight) async {
    Future<({bool? state, double tapX, double tapY})> inspect() async {
      final bytes = await capture();
      final screen = bytes == null ? null : img.decodeImage(bytes);
      if (screen == null || cancelled || labelHeight <= 0) {
        return (state: null, tapX: x, tapY: y);
      }
      final radius = (labelHeight * 0.55).round().clamp(8, 36);
      final cx = x.round().clamp(radius + 1, screen.width - radius - 2);
      final cy = y.round().clamp(radius + 1, screen.height - radius - 2);
      final left = cx - radius;
      final top = cy - radius;
      final right = cx + radius;
      final bottom = cy + radius;
      var gold = 0;
      var dark = 0;
      for (var row = top; row <= bottom; row++) {
        for (var col = left; col <= right; col++) {
          final pixel = screen.getPixel(col, row);
          // Match gold/yellow/orange or bright green checkmarks inside game checkboxes.
          final isGoldCheck = pixel.r >= 165 &&
              pixel.g >= 95 &&
              pixel.r - pixel.b >= 45 &&
              (pixel.r - pixel.g >= 20 || pixel.g >= 150);
          final isGreenCheck =
              pixel.g >= 145 && pixel.g - pixel.r >= 20 && pixel.g - pixel.b >= 30;
          if (isGoldCheck || isGreenCheck) {
            gold++;
          }
          if (pixel.r < 110 && pixel.g < 95 && pixel.b < 90) dark++;
        }
      }
      final area = (2 * radius + 1) * (2 * radius + 1);
      if (gold >= area * 0.09) {
        return (state: true, tapX: cx.toDouble(), tapY: cy.toDouble());
      }
      if (gold <= area * 0.04 && dark >= area * 0.35) {
        return (state: false, tapX: cx.toDouble(), tapY: cy.toDouble());
      }
      return (state: null, tapX: cx.toDouble(), tapY: cy.toDouble());
    }

    final before = await inspect();
    if (before.state == true) return true;
    // Tap when clearly unchecked OR when checkbox pixels are borderline (e.g. thick tan border on FHD+).
    if (!await gameGesture(before.tapX, before.tapY)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final after = await inspect();
    return after.state == true || (before.state == null && after.state == null);
  }

  Future<bool> closeModalDialog() => tapImage(
        'assets/game_vision/dialog_close.png',
        referenceScreenWidth: 720,
        searchRegion: const Rect.fromLTRB(0.72, 0.12, 0.99, 0.42),
        threshold: 0.85,
        minimumSeparation: 0.015,
      );

  Future<bool> tapGameBack() async {
    for (var attempt = 0; attempt < 2 && !cancelled; attempt++) {
      final bytes = await capture();
      final screen = bytes == null ? null : img.decodeImage(bytes);
      if (screen == null || cancelled) return false;
      final backTemplate = await _loadTemplate('assets/game_vision/game_back.png');
      if (backTemplate != null && !cancelled) {
        final backMatch = GameImageMatcher.findInImage(
          screen,
          backTemplate,
          referenceScreenWidth: 720,
          searchRegion: const Rect.fromLTRB(0.76, 0.02, 1, 0.16),
          threshold: attempt == 0 ? 0.89 : 0.86,
          minimumSeparation: 0.015,
        );
        if (backMatch != null && !cancelled) {
          // On 19.5:9 FHD+ screens (e.g. 1080x2340), the template center sits slightly
          // toward the bottom-right rim of the golden dragon button; nudge inward to
          // dead-center of the clickable dragon icon (~989, 163 on 1080x2340).
          final tapX = (backMatch.x - screen.width * 0.022)
              .clamp(screen.width * 0.84, screen.width * 0.96);
          final tapY = (backMatch.y - screen.height * 0.009)
              .clamp(screen.height * 0.04, screen.height * 0.12);
          if (await gameGesture(tapX, tapY)) return true;
        }
      }
      if (await tapImageInScreen(
        screen,
        'assets/game_vision/prison_back.png',
        referenceScreenWidth: 720,
        searchRegion: const Rect.fromLTRB(0.82, 0.02, 1, 0.16),
        threshold: attempt == 0 ? 0.86 : 0.83,
        minimumSeparation: 0.015,
      )) {
        return true;
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      } else if (!cancelled) {
        // Universal top-right header dragon back button fallback (e.g. dark-red
        // BXH Server back button whose color differs from the gold game_back.png).
        final tapX = screen.width * 0.925;
        final tapY = screen.height * 0.069;
        if (await gameGesture(tapX, tapY)) return true;
      }
    }
    return false;
  }

  Future<bool> tapImageInScreen(
    img.Image screen,
    String asset, {
    int? referenceScreenWidth,
    Rect? searchRegion,
    double threshold = 0.94,
    double minimumSeparation = 0.03,
  }) async {
    if (cancelled) return false;
    final template = await _loadTemplate(asset);
    if (template == null || cancelled) return false;

    final match = GameImageMatcher.findInImage(
      screen,
      template,
      referenceScreenWidth: referenceScreenWidth,
      searchRegion: searchRegion,
      threshold: threshold,
      minimumSeparation: minimumSeparation,
    );

    if (match == null || cancelled) return false;
    return gameGesture(match.x, match.y);
  }

  Future<bool> tapImage(
    String asset, {
    int? referenceScreenWidth,
    Rect? searchRegion,
    double threshold = 0.94,
    double minimumSeparation = 0.03,
  }) async {
    if (cancelled) return false;

    final template = await _loadTemplate(asset);
    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);

    if (template == null || screen == null || cancelled) return false;

    final match = GameImageMatcher.findInImage(
      screen,
      template,
      referenceScreenWidth: referenceScreenWidth,
      searchRegion: searchRegion,
      threshold: threshold,
      minimumSeparation: minimumSeparation,
    );

    if (match == null || cancelled) return false;

    return gameGesture(match.x, match.y);
  }
}
