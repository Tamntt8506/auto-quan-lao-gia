import 'package:flutter/services.dart';

import 'account_profile.dart';
import 'auto_scheduler.dart';

class GameText {
  final String text;
  final double x;
  final double y;
  final double height;
  final double right;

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
  String? loginIssue;

  void stop() {
    cancelled = true;
  }

  void reset() {
    cancelled = false;
    loginIssue = null;
  }

  Future<bool> openGame() async {
    if (cancelled) return false;
    return await channel.invokeMethod<bool>('openGame') ?? false;
  }

  Future<List<GameText>> scan() async {
    if (cancelled) return [];

    final data = await channel
        .invokeListMethod<dynamic>('scanGame')
        .timeout(const Duration(seconds: 15));

    return (data ?? [])
        .map((m) => GameText.fromMap(m as Map))
        .toList();
  }

  String normalize(String text) {
    return text.trim().toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<bool> tapText(String target) async {
    if (cancelled || target.trim().isEmpty) return false;

    final items = await scan();

    return tapRecognizedText(items, target);
  }

  Future<bool> tapRecognizedText(List<GameText> items, String target) async {
    final matches = items.where(
      (item) => normalize(item.text) == normalize(target),
    ).toList();

    if (cancelled || matches.length != 1) return false;

    final item = matches.single;
    return gameGesture(item.x, item.y);
  }

  Future<List<GameText>> openAccountMenu({
    required Future<bool> Function() tapRecognizedAvatar,
    Future<bool> Function(GameText)? muteEstateNotice,
    Future<bool> Function()? recoverEstateVisually,
    Future<bool> Function()? tapEntryAccountSwitchVisually,
  }) async {
    var screen = await _waitForScreen((items) =>
        _isAccountPicker(items) ||
        _isAccountForm(items) ||
        _isSavedAccountList(items) ||
        _isEstateNotice(items) ||
        _accountSwitchOnEntry(items) != null ||
        _hasLabels(items, ['Thông tin tài khoản', 'Đổi server']) ||
        _hasLabels(items, ['Thông tin người chơi', 'Cài đặt']) ||
        _isEstateHome(items));
    var estateConfirmed = false;
    Future<List<GameText>> waitAfterSwitch() => _waitForAccountScreen(
      'Sau khi bấm Đổi tài khoản, chờ hộp chọn phương thức hoặc biểu mẫu đăng nhập',
      (items) => _isAccountPicker(items) || _isAccountForm(items) ||
          _isSavedAccountList(items),
    );
    if (_isEstateNotice(screen)) {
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

    if (_accountSwitchOnEntry(screen) == null) {
      if (!_hasLabels(screen, ['Thông tin tài khoản', 'Đổi server'])) {
        if (!_hasLabels(screen, ['Thông tin người chơi', 'Cài đặt'])) {
          if (!estateConfirmed && !_isEstateHome(screen)) return [];
          loginIssue = _estateAvatarIssue;
          if (!await tapRecognizedAvatar()) return [];
          screen = await _waitForLabels(['Thông tin người chơi', 'Cài đặt']);
        }

        if (!await tapRecognizedText(screen, 'Cài đặt')) return [];
        screen = await _waitForLabels(['Thông tin tài khoản', 'Đổi server']);
      }

      if (!await tapRecognizedText(screen, 'Đổi server')) return [];
      screen = await _waitForScreen((items) => _accountSwitchOnEntry(items) != null);
    }

    final accountSwitch = _accountSwitchOnEntry(screen);
    loginIssue = 'Không bấm được Đổi tài khoản.';
    final switched = accountSwitch == null
        ? tapEntryAccountSwitchVisually != null &&
            await tapEntryAccountSwitchVisually()
        : await gameGesture(accountSwitch.x, accountSwitch.y);
    if (!switched) {
      return [];
    }
    return waitAfterSwitch();
  }

  bool _hasLoginProvider(List<GameText> screen, String provider) =>
      screen.any((item) => isLoginProvider(item, provider));

  bool isLoginProvider(GameText item, String provider) {
    final text = normalize(item.text);
    final label = 'đăng nhập $provider';
    return text == label || text.endsWith(' $label');
  }

  bool _isAccountPicker(List<GameText> screen) =>
      _hasLoginProvider(screen, 'google');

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

  // The recovery link identifies a candidate form. The next step checks
  // the dropdown arrow or the foreground submit button before tapping.
  bool _isAccountForm(List<GameText> screen) =>
      _hasLabels(screen, ['Quên mật khẩu']);

  bool _isAccountRowTime(GameText item) =>
      normalize(item.text).startsWith('thời gian đăng nhập');

  bool _isSavedAccountList(List<GameText> screen) {
    final times = screen.where(_isAccountRowTime);
    return times.length >= 2 ||
        (times.isNotEmpty && _hasLabels(screen, ['Đăng nhập tài khoản game']));
  }

  ({double x, double y})? _accountSwitchOnEntry(List<GameText> screen) {
    final pattern = RegExp(r'^đổi\s*tài\s*khoản[\s:›»>]*$');
    final candidates = screen.where((item) {
      final text = normalize(item.text);
      if (pattern.hasMatch(text)) return true;
      if (text != 'đổi' && text != 'đổi tài') return false;
      return screen.any((next) =>
          (next.y - item.y).abs() <= item.height &&
          next.x > item.right && next.x - item.right <= 5 * item.height &&
          pattern.hasMatch('$text ${normalize(next.text)}'));
    });
    if (candidates.length == 1) {
      final accountSwitch = candidates.single;
      // The server control also identifies the entry page if OCR misses Vào Game.
      final entryControls = screen.where((item) {
        final label = normalize(item.text);
        return item.y < accountSwitch.y && item.x > accountSwitch.x &&
            (label == 'vào game' || label.contains('đổi server'));
      });
      if (entryControls.isNotEmpty) return (x: accountSwitch.x, y: accountSwitch.y);
    }
    if (candidates.isNotEmpty) return null;

    // On the entry page, the two bottom links sit on opposite sides.
    final enter = screen.where((item) => normalize(item.text) == 'vào game');
    final support = screen.where((item) =>
        normalize(item.text).contains('liên hệ cskh'));
    if (enter.length != 1 || support.length != 1) return null;
    final button = enter.single;
    final link = support.single;
    final hasServerControl = screen.any((item) =>
        item.y < button.y && item.x > button.x &&
        normalize(item.text).contains('đổi server'));
    final x = 2 * button.x - link.x;
    if (!hasServerControl || link.y <= button.y ||
        link.x <= button.x || x <= 0) return null;
    return (x: x, y: link.y);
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
    required Future<bool> Function() closePlayerSettings,
    required Future<bool> Function() tapGameBack,
  }) async {
    loginIssue = 'Không mở được mục Đổi tài khoản trên màn hình game.';
    var form = await openAccountMenu(
      tapRecognizedAvatar: tapAvatar,
      muteEstateNotice: muteEstateNotice,
      recoverEstateVisually: recoverEstateVisually,
      tapEntryAccountSwitchVisually: tapEntryAccountSwitchVisually,
    );
    if (cancelled || (form.isEmpty && loginIssue == _estateAvatarIssue)) {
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

    if (!_isSavedAccountList(form)) {
      if (form.isNotEmpty) {
        loginIssue = 'Đã nhận ra biểu mẫu đăng nhập. '
            'Không bấm được mũi tên danh sách tài khoản đã lưu.';
      }
      if (!await tapSavedAccountsArrow(form)) return _uncertainOutcome;
    }
    loginIssue = 'Không tìm thấy tài khoản trong danh sách đã lưu của game.';
    if (!await selectSavedAccount(profile)) {
      return _uncertainOutcome;
    }

    Iterable<GameText> matchingUsernames(List<GameText> items) => items.where(
      (item) => item.text.trim() == profile.username.trim(),
    );
    loginIssue = 'Chưa đọc được đúng tên tài khoản trong ô đăng nhập sau khi chọn.';
    final selected = await _waitForScreen((items) =>
        matchingUsernames(items).length == 1 &&
        !items.any(_isAccountRowTime) &&
        (_isAccountForm(items) || tapVerifiedVisualSubmit != null));
    if (selected.isEmpty) return _uncertainOutcome;

    loginIssue = 'Đã đọc đúng tên tài khoản nhưng chưa xác nhận được nút Đăng nhập.';
    if (!await tapAccountFormSubmit(selected) &&
        (tapVerifiedVisualSubmit == null ||
         !await tapVerifiedVisualSubmit(matchingUsernames(selected).single))) {
      return _uncertainOutcome;
    }
    loginIssue = 'Không chọn hoặc xác minh được server trước khi vào game.';
    if (!await selectServerAndEnter(profile)) return _uncertainOutcome;

    loginIssue = 'Đã bấm Vào Game nhưng chưa nhận diện được giao diện Phủ trạch.';
    final home = await _waitForEstate(muteNotice: muteEstateNotice);
    if (home.isEmpty &&
        (recoverEstateVisually == null || !await recoverEstateVisually())) {
      return _uncertainOutcome;
    }
    loginIssue = 'Đã vào Phủ trạch nhưng chưa mở được avatar nhân vật.';
    if (!await tapAvatar()) return _uncertainOutcome;
    loginIssue = 'Đã chạm avatar nhưng chưa đọc được trang Thông tin người chơi.';
    final player = await _waitForLabels(['Thông tin người chơi', 'Cài đặt']);
    if (player.isEmpty) return _uncertainOutcome;
    final character = profile.character.trim();
    if (character.isNotEmpty &&
        player.where((item) => item.text.trim() == character).length != 1) {
      loginIssue = 'Đã vào game nhưng chưa xác minh được tên nhân vật trong hồ sơ.';
      return _uncertainOutcome;
    }
    loginIssue = 'Chưa mở được Cài đặt của nhân vật để kiểm tra server.';
    if (!await tapRecognizedText(player, 'Cài đặt')) return _uncertainOutcome;
    loginIssue = 'Chưa đọc được server trong Thông tin tài khoản.';
    final settings = await _waitForLabels(['Thông tin tài khoản', 'Đổi server']);
    final serverLine = normalize('Server:${profile.serverCode}');
    final matchingServer = settings.where(
      (item) => normalize(item.text).replaceAll(' ', '') == serverLine,
    );
    if (matchingServer.length != 1) return _uncertainOutcome;
    loginIssue = 'Đã xác minh server nhưng chưa quay lại được Phủ trạch.';
    if (!await closePlayerSettings() ||
        (await _waitForLabels(['Thông tin người chơi', 'Cài đặt'])).isEmpty ||
        !await tapGameBack()) {
      return _uncertainOutcome;
    }
    final ready = await _waitForScreen(_isEstateHome);
    if (cancelled || (ready.isEmpty &&
        (recoverEstateVisually == null || !await recoverEstateVisually()))) {
      return _uncertainOutcome;
    }
    loginIssue = null;
    return TaskOutcome.completed;
  }

  bool _isEstateNotice(List<GameText> screen) {
    final title = _hasLabels(screen, ['Thông Báo']);
    final subtitle = _hasLabels(screen, ['Hoạt Động Đặc Biệt']);
    final mute = screen.any(_isEstateMuteLabel);
    return (title && (subtitle || mute)) || (subtitle && mute);
  }

  bool _isEstateMuteLabel(GameText item) =>
      normalize(item.text) == 'hôm nay không nhắc lại';

  bool _isEstateHome(List<GameText> screen) {
    if (_isEstateNotice(screen)) return false;
    if (_hasLabels(screen, ['Xuất Phủ', 'Phủ Trạch'])) return true;
    final tabs = ['môn khách', 'phủ trạch', 'kinh thành', 'phụ bản', 'cửa tiệm'];
    final footer = screen.where((item) => tabs.contains(normalize(item.text))).toList();
    final hasEstateControl = _hasLabels(screen, ['Xuất Phủ']) ||
        _hasLabels(screen, ['Phủ Trạch']);
    return footer.any((anchor) => footer
        .where((item) => (item.y - anchor.y).abs() <= 2 * anchor.height)
        .map((item) => normalize(item.text)).toSet().length >=
        (hasEstateControl ? 3 : 4));
  }

  Future<List<GameText>> _waitForEstate({
    List<GameText>? initial,
    Future<bool> Function(GameText)? muteNotice,
  }) async {
    bool estate(List<GameText> items) => _isEstateHome(items);
    var screen = initial ??
        await _waitForScreen((items) => estate(items) || _isEstateNotice(items));
    // Several notices can be queued. Stop retrying if the close tap fails
    // to clear them after several attempts.
    for (var attempt = 0; _isEstateNotice(screen) && !cancelled; attempt++) {
      loginIssue = 'Đã vào Phủ trạch nhưng chưa đóng được hộp Thông Báo.';
      if (attempt == 4) return [];
      final title = screen.where((item) => normalize(item.text) == 'thông báo').singleOrNull;
      final subtitle = screen.where((item) =>
          normalize(item.text) == 'hoạt động đặc biệt').singleOrNull;
      final exit = screen.where((item) => normalize(item.text) == 'xuất phủ').singleOrNull;
      final header = subtitle ?? title;
      if (header == null) return [];
      final mute = screen.where((item) =>
          _isEstateMuteLabel(item) && item.y > header.y).singleOrNull;
      final x = exit?.x ?? (mute == null ? null : mute.right - 1.3 * mute.height);
      if (x == null || x <= header.x || (exit != null && exit.y >= header.y)) {
        return [];
      }
      if (mute != null && muteNotice != null) {
        loginIssue = 'Chưa xác nhận được ô Hôm nay không nhắc lại.';
        if (!await muteNotice(mute)) return [];
      }

      // The notice's X is at the upper right, just below its subtitle.
      final y = subtitle == null
          ? header.y + 1.8 * header.height
          : subtitle.y + (title != null && subtitle.y > title.y
              ? (subtitle.y - title.y) * 0.24
              : subtitle.height * 0.55);
      loginIssue = 'Đã vào Phủ trạch nhưng chưa đóng được hộp Thông Báo.';
      if (!await gameGesture(x, y)) return [];
      await Future<void>.delayed(const Duration(milliseconds: 650));
      screen = await _waitForScreen((items) => estate(items) || _isEstateNotice(items));
    }
    return !cancelled && estate(screen) ? screen : [];
  }

  Future<bool> tapAccountFormSubmit(List<GameText> screen) async {
    if (!_isAccountForm(screen)) return false;
    final recovery = screen.where(
      (item) => normalize(item.text) == 'quên mật khẩu',
    ).singleOrNull;
    if (recovery == null) return false;
    final buttons = screen.where((item) =>
        normalize(item.text) == 'đăng nhập' &&
        item.x < recovery.x && item.y > recovery.y).toList()
      ..sort((a, b) => a.y.compareTo(b.y));
    if (buttons.isEmpty) return false;
    final button = buttons.first;
    if (button.y - recovery.y > 6 * recovery.height ||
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
    var city = await scan();
    if (_hasLabels(city, ['Xuất Phủ', 'Phủ Trạch', 'Kinh Thành'])) {
      if (!await tapRecognizedText(city, 'Xuất Phủ')) return (outcome: _uncertainOutcome, confirmedAttempts: 0);
      city = await _waitForLabels(['Về Phủ', 'Kinh Thành', 'Hoàng Cung']);
    }
    if (!_hasLabels(city, ['Về Phủ', 'Kinh Thành', 'Hoàng Cung']) ||
        !await tapRecognizedText(city, 'Hoàng Cung')) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }

    final court = await _waitForLabels(['Hoàng Cung', 'Thoát', 'Khai Hoàng']);
    if (!await tapRecognizedText(court, 'Khai Hoàng')) return (outcome: _uncertainOutcome, confirmedAttempts: 0);

    final throne = await _waitForLabels(['Khai Hoàng', 'Quan phẩm của tôi'],
        matches: (item, label) => item == label || item.startsWith('$label:'));
    final alreadyClaimed = _hasLabels(throne, ['Đã lĩnh']);
    if (!alreadyClaimed) {
      if (!await tapRecognizedText(throne, 'Bái')) {
        return (outcome: _uncertainOutcome, confirmedAttempts: 0);
      }
      final result = await _waitForLabels(['Khai Hoàng', 'Đã lĩnh']);
      if (result.isEmpty) {
        return (outcome: _uncertainOutcome, confirmedAttempts: 0);
      }
    }

    final attempts = alreadyClaimed ? 0 : 1;
    if (!await tapGameBack()) {
      return (outcome: _uncertainOutcome, confirmedAttempts: attempts);
    }
    final exit = await _waitForLabels(['Hoàng Cung', 'Thoát']);
    if (!await tapRecognizedText(exit, 'Thoát')) {
      return (outcome: _uncertainOutcome, confirmedAttempts: attempts);
    }
    final returnToEstate = await _waitForLabels(['Về Phủ', 'Kinh Thành']);
    if (!await tapRecognizedText(returnToEstate, 'Về Phủ') ||
        (await _waitForScreen(_isEstateHome)).isEmpty) {
      return (outcome: _uncertainOutcome, confirmedAttempts: attempts);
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
      final expected = remaining - 1;
      if (!await tapRecognizedText(screen, 'Chế tạo 1 lần')) break;
      final reward = await _waitForScreen(
        (items) => items.any(_isSmithReward) && _hasLabels(items, ['Binh khố']),
      );
      if (!await _dismissSmithReward(reward)) break;
      screen = await _waitForScreen((items) => _smithFreeTurns(items) == expected);
      remaining = _smithFreeTurns(screen);
      if (remaining == null) break;
      count++;
    }
    if (remaining != 0 && count < limit) {
      return (outcome: _uncertainOutcome, confirmedAttempts: count);
    }
    final returned = await _returnFromCityTask(tapGameBack);
    return (
      outcome: !returned
          ? _uncertainOutcome
          : remaining == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  bool _isSmithReward(GameText item) =>
      normalize(item.text).contains('nhận được đồ bảo hộ');

  Future<bool> _dismissSmithReward(List<GameText> screen) async {
    final headers = screen.where((item) => normalize(item.text) == 'binh khố');
    final rewards = screen.where(_isSmithReward);
    if (headers.length != 1 || rewards.length != 1) return false;
    final header = headers.single;
    final reward = rewards.single;
    if (reward.y <= header.y) return false;
    // The dimmed background between the screen header and the reward is clear.
    final backgroundY = header.y + (reward.y - header.y) * 0.65;
    return gameGesture(reward.x, backgroundY);
  }

  int? _smithFreeTurns(List<GameText> screen) {
    if (!_hasLabels(screen, ['Binh khố', 'Chế tạo 1 lần', 'Chế tạo 10 lần']) ||
        screen.any(_isSmithReward)) {
      return null;
    }
    final buttons = screen.where((item) => normalize(item.text) == 'chế tạo 1 lần');
    if (buttons.length != 1) return null;
    final button = buttons.single;
    bool belowButton(GameText item, GameText button) =>
        item.y > button.y &&
        item.y - button.y <= 4 * button.height &&
        (item.x - button.x).abs() <= 4 * button.height;
    final counters = screen.where((item) => belowButton(item, button));
    final free = RegExp(r'^miễn phí hôm nay\s*:\s*([0-3])\s*/\s*1$');
    final material = RegExp(r'^([0-9]+)\s*/\s*1$');
    final counts = <int>[];
    for (final item in counters) {
      final text = normalize(item.text);
      final match = free.firstMatch(text);
      if (match != null) counts.add(int.parse(match.group(1)!));
      final stock = material.firstMatch(text)?.group(1);
      if (stock == null) continue;
      final bulkButtons = screen.where(
        (item) => normalize(item.text) == 'chế tạo 10 lần',
      );
      // Both buttons show the same stock when crafting uses materials.
      final bulkCost = RegExp('^$stock\\s*/\\s*10\$');
      if (stock == '0' ||
          (bulkButtons.length == 1 && screen.any((item) =>
              belowButton(item, bulkButtons.single) &&
              bulkCost.hasMatch(normalize(item.text))))) {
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
          (item) => normalize(item.text).contains('exp thư tịch'),
        );
    final badge = await hasReadyBadge();
    final exp = hasExp(before);
    if (badge == null || badge != exp) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }

    var count = 0;
    if (badge) {
      if (!await tapRecognizedText(before, 'Nhận Nhanh')) {
        return (outcome: _uncertainOutcome, confirmedAttempts: 0);
      }
      final after = await _waitForScreen(
        (screen) => _hasLabels(screen, labels) && !hasExp(screen),
      );
      if (after.isEmpty || await hasReadyBadge() != false) {
        return (outcome: _uncertainOutcome, confirmedAttempts: 0);
      }
      count = 1;
    }

    final returned = await _returnFromCityTask(tapGameBack);
    return (
      outcome: !returned
          ? _uncertainOutcome
          : badge ? TaskOutcome.completed : TaskOutcome.noFreeAttempts,
      confirmedAttempts: count,
    );
  }

  Future<TaskExecution> inviteLibraryTutor({
    required Future<bool> Function() tapGameBack,
  }) async {
    if (!await _openCityTask('Tàng Kinh Các')) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    final library = await _waitForLabels(['Tàng Kinh Các', 'Phụ đạo']);
    if (!await tapRecognizedText(library, 'Phụ đạo')) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    final result = await _waitForScreen(
      (screen) => _hasLabels(screen, ['Tàng Kinh Các']) && screen.any(
        (item) => normalize(item.text).contains('đã mời đồng minh phụ đạo'),
      ),
    );
    if (result.isEmpty) {
      return (outcome: _uncertainOutcome, confirmedAttempts: 0);
    }
    final returned = await _returnFromCityTask(tapGameBack);
    return (
      outcome: returned ? TaskOutcome.completed : _uncertainOutcome,
      confirmedAttempts: 1,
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
    while (!cancelled) {
      if (maxPrisoners != null && count >= maxPrisoners) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (outcome: TaskOutcome.completed, confirmedAttempts: count);
      }
      if (_isPrisonRenownReminder(screen)) {
        final headers = screen.where((item) => normalize(item.text) == 'nhà lao');
        final reminders = screen.where((item) => normalize(item.text) == 'nhắc nhở');
        if (headers.length != 1 || reminders.length != 1) return uncertain();
        final header = headers.single;
        final reminder = reminders.single;
        if (reminder.y <= header.y ||
            !await gameGesture(reminder.x, (reminder.y + header.y) / 2)) {
          return uncertain();
        }
        final dismissed = await _waitForScreen((items) =>
            _prisonRenown(items) != null &&
            !_hasLabels(items, ['Nhắc nhở']) &&
            !_hasLabels(items, ['Đến Ải']));
        if (dismissed.isEmpty || !await _returnFromCityTask(tapGameBack)) {
          return uncertain();
        }
        return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: count);
      }
      final renown = _prisonRenown(screen);
      if (renown == null) return uncertain();
      final intro = screen.where((item) =>
          RegExp(r'^phạm nhân\s+[0-9]+$').hasMatch(normalize(item.text)));
      if (intro.isNotEmpty) {
        final headers = screen.where((item) => normalize(item.text) == 'nhà lao');
        if (intro.length != 1 || headers.length != 1) return uncertain();
        final title = intro.single;
        final header = headers.single;
        if (title.y <= header.y ||
            !await gameGesture(title.x, (title.y + header.y) / 2)) {
          return uncertain();
        }
        screen = await _waitForScreen((items) =>
            _prisonRenown(items) == renown &&
            items.every((item) => normalize(item.text) != normalize(title.text)));
        if (screen.isEmpty) return uncertain();
      }
      if (renown == 0) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: count);
      }
      final quick = screen.where(
        (item) => normalize(item.text) == 'giáo dục nhanh',
      );
      if (quick.length != 1 || !await ensureQuickEducation(quick.single)) {
        return uncertain();
      }
      final prompts = screen.where((item) =>
          normalize(item.text).contains('nhấp để trừng'));
      final names = screen.where((item) =>
          normalize(item.text).startsWith('phạm nhân:'));
      if (prompts.length == 1 && names.length == 1) {
        final prompt = prompts.single;
        final name = names.single;
        if (name.y <= prompt.y ||
            !await gameGesture(prompt.x, (prompt.y + name.y) / 2)) {
          return uncertain();
        }
      } else {
        final inmates = screen.where((item) => normalize(item.text) == 'tử tù');
        final headers = screen.where((item) => normalize(item.text) == 'nhà lao');
        if (inmates.length != 1 || headers.length != 1) return uncertain();
        final inmate = inmates.single;
        final height = inmate.y - headers.single.y;
        if (height <= 0 || !await gameGesture(inmate.x, inmate.y - height * 0.2)) {
          return uncertain();
        }
      }
      screen = await _waitForScreen((items) {
        final updated = _prisonRenown(items);
        return _isPrisonRenownReminder(items) ||
            (updated != null && updated < renown);
      });
      if (screen.isEmpty) return uncertain();
      final updated = _prisonRenown(screen);
      if (updated != null && updated < renown) count++;
      if (maxPrisoners != null && count >= maxPrisoners) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (outcome: TaskOutcome.completed, confirmedAttempts: count);
      }
    }
    return uncertain();
  }

  bool _isPrisonRenownReminder(List<GameText> screen) =>
      _hasLabels(screen, ['Nhà lao', 'Nhắc nhở', 'Đến Ải']) &&
      screen.any((item) => normalize(item.text).contains(
        'chiến thắng ải sẽ nhận được càng nhiều danh vọng',
      ));

  int? _prisonRenown(List<GameText> screen) {
    if (!_hasLabels(screen, ['Nhà lao', 'Giáo dục Nhanh'])) return null;
    final pattern = RegExp(r'^danh vọng hiện tại\s*:\s*([0-9]+)\s*/\s*([0-9]+)$');
    final rows = screen
        .map((item) => pattern.firstMatch(normalize(item.text)))
        .whereType<RegExpMatch>();
    if (rows.length != 1) return null;
    final current = int.parse(rows.single.group(1)!);
    final maximum = int.parse(rows.single.group(2)!);
    return maximum > 0 && current <= maximum ? current : null;
  }

  Future<TaskExecution> runEstate({
    required Future<bool> Function() tapGameBack,
    required Future<void> Function(String activity, int count) recordActivity,
  }) async {
    final activities = <String, Future<TaskExecution> Function()>{
      'Chính vụ': () => runGovernmentAffairs(
        openGovernmentAffairs: () => _openEstateActivity(['Sư gia', 'Tiểu Sư Gia']),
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
    for (final activity in activities.entries) {
      final result = await activity.value();
      if (result.confirmedAttempts > 0) {
        count += result.confirmedAttempts;
        await recordActivity(activity.key, result.confirmedAttempts);
      }
      if (result.outcome != TaskOutcome.completed &&
          result.outcome != TaskOutcome.noFreeAttempts) {
        return (outcome: result.outcome, confirmedAttempts: count);
      }
    }
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  Future<bool> _openEstateActivity(List<String> labels) async {
    final screen = await _waitForScreen((items) =>
        _isEstateHome(items) &&
        labels.any((label) => _hasLabels(items, [label])));
    final targets = screen.where((item) => labels.any(
        (label) => normalize(label) == normalize(item.text)));
    if (targets.length != 1) return false;
    return gameGesture(targets.single.x, targets.single.y);
  }

  Future<TaskExecution> _runChildren(Future<bool> Function() tapGameBack) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openEstateActivity(['Hài Nhi'])) return uncertain();

    final screen = await _waitForScreen((items) => _childrenQuickButton(items) != null);
    final button = _childrenQuickButton(screen);
    if (button == null) return uncertain();
    if (!button.exhausted) {
      if (!await gameGesture(button.x, button.y)) return uncertain();
      final after = await _waitForScreen(
        (items) => _childrenQuickButton(items)?.exhausted == true,
      );
      if (after.isEmpty) return uncertain();
      count = 1;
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

  ({double x, double y, bool exhausted})? _childrenQuickButton(
    List<GameText> screen,
  ) {
    if (!_hasLabels(screen, ['Hài nhi của tôi'])) return null;
    final lists = screen.where((item) => normalize(item.text).startsWith('chỗ hiện tại'));
    if (lists.length != 1) return null;
    final list = lists.single;
    final candidates = <({double x, double y, bool exhausted})>[];
    for (final item in screen) {
      if (item.y <= list.y || item.x >= list.x) continue;
      final label = normalize(item.text);
      if (label == 'nuôi nhanh' || label == 'hồi phục nhanh') {
        candidates.add((x: item.x, y: item.y, exhausted: label == 'hồi phục nhanh'));
      } else if (label == 'nuôi' || label == 'hồi phục') {
        final suffix = screen.where((next) =>
            normalize(next.text) == 'nhanh' &&
            next.y > item.y &&
            next.y - item.y <= 2 * item.height &&
            (next.x - item.x).abs() <= item.height);
        if (suffix.length == 1) {
          candidates.add((
            x: item.x,
            y: (item.y + suffix.single.y) / 2,
            exhausted: label == 'hồi phục',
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

    var screen = await _waitForScreen((items) => _governmentTurns(items) != null);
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
      final counter = turns.counter!;
      final reward = RegExp(r'^chính tích\s*\+\s*[1-9][0-9]*$');
      final choices = screen.where((item) =>
          item.y > counter.y && reward.hasMatch(normalize(item.text)));
      if (choices.length != 1) return uncertain();
      final choice = choices.single;
      if (!await gameGesture(choice.x, choice.y)) return uncertain();
      screen = await _waitForScreen((items) {
        final updated = _governmentTurns(items);
        return updated != null && updated.remaining == turns.remaining - 1;
      });
      if (screen.isEmpty) return uncertain();
      count++;
    }
    return uncertain();
  }

  ({int remaining, GameText? counter})? _governmentTurns(List<GameText> screen) {
    if (!_hasLabels(screen, ['Xử lý chính vụ'])) return null;
    if (_hasLabels(screen, ['Chưa có chính vụ cần xử lý'])) {
      return (remaining: 0, counter: null);
    }
    final pattern =
        RegExp(r'^sự kiện chính vụ\s*:?\s*([0-9]+)\s*/\s*([0-9]+)$');
    final counters = screen.where((item) => pattern.hasMatch(normalize(item.text)));
    if (counters.length != 1) return null;
    final counter = counters.single;
    final match = pattern.firstMatch(normalize(counter.text))!;
    final current = int.parse(match.group(1)!);
    final maximum = int.parse(match.group(2)!);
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

    bool exhausted(List<GameText> screen) =>
        _hasLabels(screen, ['Kinh doanh tư sản']) &&
        screen.where((item) => normalize(item.text) == 'hồi phục').length == 3;
    final screen = await _waitForScreen((items) =>
        _hasLabels(items, ['Kinh doanh tư sản']) &&
        (exhausted(items) || _estateQuickCollection(items) != null));
    if (screen.isEmpty) return uncertain();
    if (!exhausted(screen)) {
      final button = _estateQuickCollection(screen);
      if (button == null || !await gameGesture(button.x, button.y)) {
        return uncertain();
      }
      if ((await _waitForScreen(exhausted)).isEmpty) return uncertain();
      count = 1;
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
    final business = screen.where((item) => normalize(item.text) == 'kinh doanh');
    if (business.isEmpty) return null;
    bool belowBusiness(GameText item) =>
        business.every((button) => item.y > button.y && item.x < button.x);
    final full = screen.where((item) =>
        belowBusiness(item) && normalize(item.text) == 'trưng thu nhanh');
    if (full.length == 1) return (x: full.single.x, y: full.single.y);
    final tops = screen.where((item) =>
        belowBusiness(item) && normalize(item.text) == 'trưng thu');
    if (tops.length != 1) return null;
    final top = tops.single;
    final bottoms = screen.where((item) =>
        normalize(item.text) == 'nhanh' &&
        item.y > top.y &&
        item.y - top.y <= 2 * top.height &&
        (item.x - top.x).abs() <= top.height);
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

    var screen = await _waitForScreen((items) => _confidantEnergy(items) != null);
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
          (item) => normalize(item.text) == 'truyền gọi nhanh',
        );
        if (toggles.length != 1 ||
            !screen.any((item) => normalize(item.text).endsWith('ngẫu nhiên'))) {
          return uncertain();
        }
        final toggle = toggles.single;
        if (!await gameGesture(toggle.right + 1.2 * toggle.height, toggle.y)) {
          return uncertain();
        }
        screen = await _waitForScreen((items) =>
            _confidantEnergy(items) == energy &&
            _confidantQuickButton(items) != null);
        button = _confidantQuickButton(screen);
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
          items.any((item) => normalize(item.text).contains(
              'truyền gọi nhanh sẽ không sinh con'));
      bool reward(List<GameText> items) =>
          _hasLabels(items, ['Truyền gọi nhanh không sinh con']) &&
          items.any((item) => normalize(item.text).startsWith('exp tri kỷ'));
      screen = await _waitForScreen((items) =>
          confirmation(items) || reward(items) || confirmedUse(items));
      if (confirmation(screen)) {
        if (!await tapRecognizedText(screen, 'Xác nhận')) return uncertain();
        screen = await _waitForScreen((items) => reward(items) || confirmedUse(items));
      }
      if (reward(screen)) {
        // The reward screen has a blank area below the reward cards.
        if (!await gameGesture(button.x, button.y * 0.92)) return uncertain();
        screen = await _waitForScreen(confirmedUse);
      }
      if (!confirmedUse(screen)) return uncertain();
      count += energy - _confidantEnergy(screen)!;
    }
    return uncertain();
  }

  ({double x, double y})? _confidantQuickButton(List<GameText> screen) {
    final labels = screen
        .where((item) => normalize(item.text) == 'truyền gọi nhanh')
        .toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    if (labels.isEmpty || labels.length > 2) return null;
    final toggle = labels.first;
    bool isRightButton(GameText item) =>
        item.x - toggle.x > 5 * toggle.height &&
        (item.y - toggle.y).abs() < 3 * toggle.height;
    if (labels.length == 2) {
      final button = labels.last;
      return isRightButton(button) ? (x: button.x, y: button.y) : null;
    }
    final tops = screen.where((item) =>
        normalize(item.text) == 'truyền gọi' && isRightButton(item));
    if (tops.length != 1) return null;
    final top = tops.single;
    final bottoms = screen.where((item) =>
        normalize(item.text) == 'nhanh' &&
        item.y > top.y &&
        item.y - top.y <= 2 * top.height &&
        (item.x - top.x).abs() <= 2 * top.height);
    if (bottoms.length != 1) return null;
    return (x: top.x, y: (top.y + bottoms.single.y) / 2);
  }

  int? _confidantEnergy(List<GameText> screen) {
    if (!_hasLabels(screen, ['Đã kết giao', 'Chưa kết giao', 'Tình cảm'])) {
      return null;
    }
    final timer = RegExp(r'^tinh lực\s*:\s*[0-9]{2}:[0-9]{2}:[0-9]{2}$');
    final refill = screen.any((item) => normalize(item.text).startsWith('hồi phục'));
    if (refill) {
      return screen.any((item) => timer.hasMatch(normalize(item.text))) ? 0 : null;
    }
    final ratio = RegExp(r'^tinh lực\s*:\s*([0-9]+)\s*/\s*([0-9]+)$');
    final matches = screen
        .map((item) => ratio.firstMatch(normalize(item.text)))
        .whereType<RegExpMatch>();
    if (matches.length != 1) return null;
    final current = int.parse(matches.single.group(1)!);
    final maximum = int.parse(matches.single.group(2)!);
    return maximum > 0 && current <= maximum ? current : null;
  }

  Future<TaskExecution> runQuickResourceTask({
    required String task,
    required int limit,
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    final label = normalize(task);
    final trade = label == 'thông thương';
    if ((!trade && label != 'thảo phạt') ||
        limit <= 0 || !await _openCityTask(task)) return uncertain();
    final progressPattern = trade
        ? RegExp(r'^([0-9]+)\s*[.．]\s*[^0-9\s]')
        : RegExp(r'^vòng thứ\s+([0-9]+)$');
    Iterable<GameText> markers(List<GameText> screen) => screen.where(
      (item) => progressPattern.hasMatch(normalize(item.text)),
    );
    bool hasMap(List<GameText> screen) =>
        _hasLabels(screen, trade ? ['Thoát', 'Quy Tắc'] : [task]);
    final prompt = trade
        ? 'hãy chọn cứ điểm muốn đẩy tới'
        : 'hãy chọn số lượt mà bạn muốn đẩy tới';
    final costLabel = trade ? 'tiêu hao ngân lượng' : 'binh lính tiêu hao';
    final sliderOffset = trade ? 0.72 : 0.75;
    final rewardPattern = trade
        ? RegExp(r'^thông thương thành công\s+([0-9]+)\s+quốc gia')
        : RegExp(r'^thảo phạt nhanh\s+([0-9]+)\s+lượt phạm nhân');

    final start = await _waitForScreen(
      (items) => hasMap(items) && markers(items).length == 1,
    );
    final stage = markers(start);
    if (stage.length != 1) return uncertain();
    final heading = stage.single;
    final round = int.parse(progressPattern.firstMatch(normalize(heading.text))!.group(1)!);
    final quickButtons = start.where((item) =>
        item.x < heading.x && item.y > heading.y &&
        normalize(item.text) == '$label nhanh');
    GameText? open = quickButtons.length == 1 ? quickButtons.single : null;
    if (open == null && quickButtons.isEmpty) {
      final bottoms = start.where((item) =>
          item.x < heading.x && item.y > heading.y && normalize(item.text) == 'nhanh');
      if (bottoms.length != 1) return uncertain();
      final bottom = bottoms.single;
      final above = start.where((item) =>
          item.y < bottom.y && bottom.y - item.y <= 3 * bottom.height &&
          (item.x - bottom.x).abs() <= 2 * bottom.height).toList()
        ..sort((a, b) => a.y.compareTo(b.y));
      if (!above.map((item) => normalize(item.text)).join(' ').endsWith(label)) {
        return uncertain();
      }
      open = bottom;
    }
    if (open == null || !await gameGesture(open.x, open.y)) return uncertain();

    selectionOf(List<GameText> items) => _resourceSelection(
      items, label: label, prompt: prompt, costLabel: costLabel,
    );
    var screen = await _waitForScreen((items) => selectionOf(items) != null);
    var selection = selectionOf(screen);
    while (!cancelled && selection != null && selection.turns != limit) {
      final previous = selection.turns;
      final increase = previous < limit;
      final center = selection.confirm.x;
      final controlX = center * (increase ? 1 + sliderOffset : 1 - sliderOffset);
      final controlY = (selection.number.y + selection.cost.y) / 2;
      if (!await gameGesture(controlX, controlY)) return uncertain();
      screen = await _waitForScreen((items) {
        final next = selectionOf(items)?.turns;
        return next != null &&
            (increase ? next > previous && next <= limit
                      : next < previous && next >= limit);
      });
      selection = selectionOf(screen);
    }
    if (selection == null || selection.turns != limit ||
        !selection.affordable ||
        !await gameGesture(selection.confirm.x, selection.confirm.y)) {
      return uncertain();
    }

    final result = await _waitForScreen((items) => items.any(
      (item) => rewardPattern.hasMatch(normalize(item.text)),
    ));
    final rewards = result
        .map((item) => rewardPattern.firstMatch(normalize(item.text)))
        .whereType<RegExpMatch>();
    if (rewards.length != 1) return uncertain();
    final actual = int.parse(rewards.single.group(1)!);
    if (actual <= 0 || actual > limit) return uncertain();
    count = actual;
    if (!await gameGesture(heading.x, open.y * 0.9)) return uncertain();
    if ((await _waitForScreen((items) =>
        hasMap(items) && markers(items).length == 1 &&
        int.parse(progressPattern.firstMatch(
          normalize(markers(items).single.text),
        )!.group(1)!) == round + actual &&
        items.every((item) => !rewardPattern.hasMatch(normalize(item.text))))).isEmpty ||
        !await _returnFromCityTask(
          trade ? () => tapText('Thoát') : tapGameBack,
        )) {
      return uncertain();
    }
    return (
      outcome: count == limit ? TaskOutcome.completed : _uncertainOutcome,
      confirmedAttempts: count,
    );
  }

  ({int turns, GameText number, GameText cost, GameText confirm, bool affordable})?
      _resourceSelection(
    List<GameText> screen, {
    required String label,
    required String prompt,
    required String costLabel,
  }) {
    if (!_hasLabels(screen, ['$label nhanh'])) return null;
    final instructions = screen.where((item) =>
        normalize(item.text).startsWith(prompt));
    if (instructions.length != 1) return null;
    final costPattern = RegExp(
      '^${RegExp.escape(costLabel)}'
      r'\s*:\s*([0-9]+(?:[.,][0-9]+)?\s*[kmbt]?)\s*/\s*'
      r'([0-9]+(?:[.,][0-9]+)?\s*[kmbt]?)$',
    );
    final costs = screen.where((item) => costPattern.hasMatch(normalize(item.text)));
    if (costs.length != 1) return null;
    final cost = costs.single;
    final numbers = screen.where((item) =>
        item.y > instructions.single.y && item.y < cost.y &&
        RegExp(r'^[0-9]+$').hasMatch(normalize(item.text)));
    final confirms = screen.where((item) =>
        item.y > cost.y && item.y - cost.y <= 10 * cost.height &&
        (item.x - cost.x).abs() <= 2 * cost.height &&
        normalize(item.text) == label);
    if (numbers.length != 1 || confirms.length != 1) return null;
    final amounts = costPattern.firstMatch(normalize(cost.text))!;
    double amount(String value) {
      final unit = value.trim().split('').last;
      final scale = {'k': 1e3, 'm': 1e6, 'b': 1e9, 't': 1e12}[unit];
      final digits = scale == null ? value : value.trim().substring(0, value.trim().length - 1);
      return double.parse(digits.trim().replaceAll(',', '.')) * (scale ?? 1);
    }
    return (
      turns: int.parse(normalize(numbers.single.text)),
      number: numbers.single,
      cost: cost,
      confirm: confirms.single,
      affordable: amount(amounts.group(1)!) <= amount(amounts.group(2)!),
    );
  }

  Future<TaskExecution> runVisits({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask('Thăm hỏi')) return uncertain();

    var screen = await _waitForScreen((items) => _visitStamina(items) != null);
    while (!cancelled) {
      final stamina = _visitStamina(screen);
      if (stamina == null) return uncertain();
      if (stamina == 0) {
        if (!await _returnFromCityTask(tapGameBack)) return uncertain();
        return (outcome: TaskOutcome.noFreeAttempts, confirmedAttempts: count);
      }
      var button = _quickVisitButton(screen);
      if (button == null) {
        final toggles = screen.where((item) => normalize(item.text) == 'thăm nhanh');
        if (toggles.length != 1 || !_hasLabels(screen, ['Thăm'])) {
          return uncertain();
        }
        final toggle = toggles.single;
        final checkboxX = toggle.x - (toggle.right - toggle.x) - 1.8 * toggle.height;
        if (checkboxX <= 0 || !await gameGesture(checkboxX, toggle.y)) {
          return uncertain();
        }
        screen = await _waitForScreen((items) =>
            _visitStamina(items) == stamina && _quickVisitButton(items) != null);
        button = _quickVisitButton(screen);
      }
      if (button == null || !await gameGesture(button.x, button.y)) {
        return uncertain();
      }
      screen = await _waitForScreen((items) {
        final remaining = _visitStamina(items);
        return remaining != null && remaining < stamina;
      });
      final remaining = _visitStamina(screen);
      if (remaining == null) return uncertain();
      count += stamina - remaining;
    }
    return uncertain();
  }

  GameText? _quickVisitButton(List<GameText> screen) {
    final labels = screen
        .where((item) => normalize(item.text) == 'thăm nhanh')
        .toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    if (labels.length != 2) return null;
    final toggle = labels.first;
    final button = labels.last;
    return button.x - toggle.x > 5 * toggle.height &&
            (button.y - toggle.y).abs() <= toggle.height
        ? button
        : null;
  }

  int? _visitStamina(List<GameText> screen) {
    if (!_hasLabels(screen, ['Thăm hỏi', 'Thăm nhanh'])) return null;
    final refill = screen.any((item) => normalize(item.text).startsWith('hồi phục'));
    final timer = RegExp(r'^thể lực\s*:\s*[0-9]{2}:[0-9]{2}:[0-9]{2}$');
    if (refill && screen.any((item) => timer.hasMatch(normalize(item.text)))) {
      return 0;
    }
    if (refill) return null;
    final ratio = RegExp(r'^thể lực\s*:\s*([0-9]+)\s*/\s*([0-9]+)$');
    final rows = screen
        .map((item) => ratio.firstMatch(normalize(item.text)))
        .whereType<RegExpMatch>();
    if (rows.length != 1) return null;
    final current = int.parse(rows.single.group(1)!);
    final maximum = int.parse(rows.single.group(2)!);
    return maximum > 0 && current <= maximum ? current : null;
  }

  Future<TaskExecution> collectRankingWorship({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    if (!await _openCityTask('Bảng xếp hạng')) return uncertain();

    bool isRankingScreen(List<GameText> items) =>
        _hasLabels(items, ['Bảng xếp hạng']) ||
        _hasLabels(items, ['Bảng Thế Lực']) ||
        _hasLabels(items, ['Bảng Ải']) ||
        _hasLabels(items, ['Bảng Thân Mật']);

    var screen = await _waitForScreen((items) =>
        isRankingScreen(items) &&
        items.any((i) {
          final t = normalize(i.text);
          return t == 'mộ bái' || t == 'đã mộ bái' || t == 'thỉnh an';
        }));
    if (screen.isEmpty) return uncertain();

    final tabNames = ['Bảng Thế Lực', 'Bảng Ải', 'Bảng Thân Mật'];
    final visitedTabs = <String>{};

    while (!cancelled) {
      final worship = screen.where((item) {
        final t = normalize(item.text);
        return t == 'mộ bái' || t == 'thỉnh an';
      }).toList();
      if (worship.length == 1) {
        final btn = worship.single;
        if (!await gameGesture(btn.x, btn.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 550));
        final after = await _waitForScreen((items) =>
            items.any((i) => normalize(i.text) == 'đã mộ bái') ||
            items.any((i) => normalize(i.text).contains('nguyên bảo')));
        if (after.isEmpty) return uncertain();
        if (!after.any((i) => normalize(i.text) == 'đã mộ bái')) {
          await gameGesture(btn.x, btn.y * 0.45);
          final settled = await _waitForScreen(
            (items) => items.any((i) => normalize(i.text) == 'đã mộ bái'),
          );
          if (settled.isEmpty) return uncertain();
          screen = settled;
        } else {
          screen = after;
        }
        count++;
      }

      final nextTab = tabNames.firstWhere(
        (name) =>
            !visitedTabs.contains(name) && _hasLabels(screen, [name]),
        orElse: () => '',
      );
      if (nextTab.isEmpty) break;
      visitedTabs.add(nextTab);
      if (!await tapRecognizedText(screen, nextTab)) break;
      await Future<void>.delayed(const Duration(milliseconds: 450));
      final switched = await _waitForScreen((items) =>
          isRankingScreen(items) &&
          items.any((i) {
            final t = normalize(i.text);
            return t == 'mộ bái' || t == 'đã mộ bái' || t == 'thỉnh an';
          }));
      if (switched.isEmpty) break;
      screen = switched;
    }

    if (!await _returnFromCityTask(tapGameBack)) return uncertain();
    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  Future<TaskExecution> collectDailyMail({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);
    final home = await _waitForScreen(_isEstateHome);
    if (home.isEmpty) return uncertain();
    final mailBtn = home.where((item) {
      final t = normalize(item.text);
      return t == 'thư' || t == 'hòm thư';
    }).toList();
    if (mailBtn.length != 1 || !await gameGesture(mailBtn.single.x, mailBtn.single.y)) {
      return uncertain();
    }

    bool isMailScreen(List<GameText> items) =>
        _hasLabels(items, ['Thư']) || _hasLabels(items, ['Hòm thư']);
    final screen = await _waitForScreen((items) =>
        isMailScreen(items) &&
        items.any((i) {
          final t = normalize(i.text);
          return t == 'nhận nhanh' ||
              t == 'nhận hết' ||
              t.contains('chưa có thư') ||
              t.contains('không có thư');
        }));
    if (screen.isEmpty) return uncertain();

    final claimBtns = screen.where((item) {
      final t = normalize(item.text);
      return t == 'nhận nhanh' || t == 'nhận hết';
    }).toList();
    if (claimBtns.length == 1) {
      final btn = claimBtns.single;
      if (!await gameGesture(btn.x, btn.y)) return uncertain();
      await Future<void>.delayed(const Duration(milliseconds: 550));
      final done = await _waitForScreen((items) =>
          isMailScreen(items) &&
          !items.any((i) {
            final t = normalize(i.text);
            return t == 'nhận nhanh' || t == 'nhận hết';
          }));
      if (done.isEmpty) return uncertain();
      count = 1;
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

  Future<TaskExecution> runLibraryStudy({
    required Future<bool> Function() tapGameBack,
  }) async {
    var count = 0;
    TaskExecution uncertain() =>
        (outcome: _uncertainOutcome, confirmedAttempts: count);

    var openedFromCity = false;
    final initial = await _waitForScreen((items) =>
        _isEstateHome(items) ||
        _hasLabels(items, ['Về Phủ', 'Kinh Thành', 'Thư Viện']) ||
        _hasLabels(items, ['Thư Viện']));
    if (initial.isEmpty) return uncertain();

    if (!_hasLabels(initial, ['Thư Viện']) || _isEstateHome(initial)) {
      if (_isEstateHome(initial)) {
        if (!_hasLabels(initial, ['Thư Viện']) ||
            !await tapRecognizedText(initial, 'Thư Viện')) {
          return uncertain();
        }
      } else {
        openedFromCity = true;
        if (!await tapRecognizedText(initial, 'Thư Viện')) return uncertain();
      }
    }

    bool isLibraryScreen(List<GameText> items) =>
        _hasLabels(items, ['Thư Viện']) && !_isEstateHome(items);

    bool isTimer(GameText item) =>
        RegExp(r'^[0-9]{2}:[0-9]{2}:[0-9]{2}$').hasMatch(normalize(item.text)) ||
        normalize(item.text).contains('đang học');

    var screen = await _waitForScreen(isLibraryScreen);
    if (screen.isEmpty) return uncertain();
    var triedQuick = false;

    for (var step = 0; step < 12 && !cancelled; step++) {
      final header = screen
          .where((item) => normalize(item.text) == 'thư viện')
          .firstOrNull;
      if (header == null) return uncertain();

      List<GameText> buttonsNamed(Set<String> labels) => screen
          .where((item) =>
              item.y > header.y && labels.contains(normalize(item.text)))
          .toList()
        ..sort((a, b) => a.y.compareTo(b.y));

      // 1. Claim completed study rewards first.
      final claimBtns = buttonsNamed({'nhận nhanh', 'hoàn thành', 'nhận'});
      if (claimBtns.isNotEmpty) {
        final btn = claimBtns.first;
        if (!await gameGesture(btn.x, btn.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 550));
        final afterClaim = await _waitForScreen((items) =>
            isLibraryScreen(items) ||
            items.any((i) {
              final t = normalize(i.text);
              return t.contains('exp') ||
                  t.contains('kỹ năng') ||
                  t.contains('thư tịch');
            }));
        if (afterClaim.isEmpty) return uncertain();
        if (!isLibraryScreen(afterClaim) ||
            afterClaim.any((i) => normalize(i.text).contains('exp'))) {
          await gameGesture(header.x, header.y + 3 * header.height);
          await Future<void>.delayed(const Duration(milliseconds: 450));
          screen = await _waitForScreen(isLibraryScreen);
        } else {
          screen = afterClaim;
        }
        if (screen.isEmpty) return uncertain();
        triedQuick = false;
        count++;
        continue;
      }

      // 2. Quick-assign retainers if available (works even when empty seats are "+" icons).
      final quickBtns = buttonsNamed({'học nhanh', 'học tập nhanh'});
      final seatBtns = buttonsNamed({'chọn môn khách', 'học tập', 'phái', 'phái đi'});
      if (quickBtns.isNotEmpty && !triedQuick) {
        triedQuick = true;
        final beforeTimers = screen.where(isTimer).length;
        final quick = quickBtns.first;
        if (!await gameGesture(quick.x, quick.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 550));
        final afterQuick = await _waitForScreen((items) =>
            isLibraryScreen(items) ||
            _hasLabels(items, ['Xác nhận', 'Hủy']));
        if (afterQuick.isEmpty) return uncertain();
        if (_hasLabels(afterQuick, ['Xác nhận', 'Hủy'])) {
          if (!await tapRecognizedText(afterQuick, 'Xác nhận')) return uncertain();
          await Future<void>.delayed(const Duration(milliseconds: 450));
          screen = await _waitForScreen(isLibraryScreen);
        } else {
          screen = afterQuick;
        }
        if (screen.isEmpty) return uncertain();
        final afterTimers = screen.where(isTimer).length;
        if (afterTimers > beforeTimers ||
            buttonsNamed({'chọn môn khách', 'học tập', 'phái', 'phái đi'}).length <
                seatBtns.length) {
          count++;
          continue;
        }
      }

      // 3. Assign an individual empty study slot via retainer picker.
      if (seatBtns.isNotEmpty) {
        final seat = seatBtns.first;
        if (!await gameGesture(seat.x, seat.y)) return uncertain();
        await Future<void>.delayed(const Duration(milliseconds: 450));
        final picker = await _waitForScreen((items) =>
            items.any((i) {
              final t = normalize(i.text);
              return t == 'chọn môn khách' ||
                  t == 'học tập' ||
                  t == 'phái' ||
                  t == 'chọn' ||
                  t.contains('không có môn khách') ||
                  t.contains('đã hết');
            }) &&
            !isLibraryScreen(items));
        if (picker.isEmpty) return uncertain();
        if (picker.any((i) {
          final t = normalize(i.text);
          return t.contains('không có môn khách') || t.contains('đã hết');
        })) {
          await tapGameBack();
          screen = await _waitForScreen(isLibraryScreen);
          break;
        }
        final pickBtn = picker
            .where((i) {
              final t = normalize(i.text);
              return t == 'học tập' || t == 'phái' || t == 'chọn';
            })
            .toList()
          ..sort((a, b) => a.y.compareTo(b.y));
        if (pickBtn.isEmpty || !await gameGesture(pickBtn.first.x, pickBtn.first.y)) {
          return uncertain();
        }
        await Future<void>.delayed(const Duration(milliseconds: 450));
        screen = await _waitForScreen(isLibraryScreen);
        if (screen.isEmpty) return uncertain();
        count++;
        continue;
      }

      // No claimable or empty slots remain (all slots studying or full).
      break;
    }

    final returned = openedFromCity
        ? await _returnFromCityTask(tapGameBack)
        : (await tapGameBack() && (await _waitForScreen(_isEstateHome)).isNotEmpty);
    if (!returned) return uncertain();

    return (
      outcome: count == 0 ? TaskOutcome.noFreeAttempts : TaskOutcome.completed,
      confirmedAttempts: count,
    );
  }

  Future<bool> _openCityTask(String task) async {
    var city = await scan();
    if (_hasLabels(city, ['Xuất Phủ', 'Phủ Trạch', 'Kinh Thành'])) {
      if (!await tapRecognizedText(city, 'Xuất Phủ')) return false;
      city = await _waitForLabels(['Về Phủ', 'Kinh Thành', task]);
    }
    return _hasLabels(city, ['Về Phủ', 'Kinh Thành', task]) &&
        await tapRecognizedText(city, task);
  }

  Future<bool> _returnFromCityTask(Future<bool> Function() tapGameBack) async {
    if (!await tapGameBack()) return false;
    final city = await _waitForLabels(['Về Phủ', 'Kinh Thành']);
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
    while (!cancelled) {
      final screen = await _waitForScreen((items) => rowTimes(items).isNotEmpty);
      final times = rowTimes(screen);
      if (times.isEmpty) {
        loginIssue = 'Không nhận diện được các hàng tài khoản đã lưu trong game.';
        return false;
      }
      final names = screen.where(
        (item) => times.any((time) {
              final gap = time.y - item.y;
              final left = 2 * item.x - item.right;
              final timeLeft = 2 * time.x - time.right;
              return gap > 0 && gap <= 3.2 * item.height &&
                  (timeLeft - left).abs() <= 2.5 * item.height;
            }),
      ).toList();
      final exactRows = names.where((item) => item.text.trim() == username).toList();
      final rows = exactRows.isNotEmpty
          ? exactRows
          : names.where((item) => normalize(item.text) == normalize(username)).toList();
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
        // When 3+ rows are visible, keep ~1 row of overlap to avoid skipping an entry.
        final targetTop = times.length >= 3
            ? times.first.y + (times.last.y - times.first.y) * 0.35
            : times.first.y;
        swipe = (x: times.first.x, top: targetTop, bottom: times.last.y);
      }
      if (swipe == null && times.length == 1) {
        final title = screen.where((item) =>
            normalize(item.text) == 'đăng nhập tài khoản game').singleOrNull;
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
      // Compare both the visible rows and their positions. A frame with
      // partial OCR can change the signature without ending the search.
      final visibleRows = [...names, ...times]
        ..sort((a, b) => a.y.compareTo(b.y));
      final viewport = visibleRows.map((item) =>
          (normalize(item.text), (item.y / 4).round())).toList();
      final signature = viewport.toString();
      unchangedSwipes = signature == previousViewport ? unchangedSwipes + 1 : 0;
      previousViewport = signature;
      if (unchangedSwipes >= 3) {
        loginIssue = 'Danh sách không cuộn thêm. Chưa thấy hồ sơ đã chọn.';
        return false;
      }
      if (!await gameGesture(
        swipe.x,
        swipe.bottom,
        endX: swipe.x,
        endY: swipe.top,
        durationMs: 650,
        holdAtEnd: true,
      )) {
        loginIssue = 'Không cuộn được danh sách tài khoản trong game.';
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 550));
    }
    return false;
  }

  Future<bool> selectServerAndEnter(AccountProfile profile) async {
    final serverCode = RegExp(r'^vnm\s*[-–—]?\s*s\s*([0-9]+)(?:\s+đổi\s*server)?$');
    bool matchesProfile(GameText item) =>
        serverCode.firstMatch(normalize(item.text))?.group(1) ==
        profile.server.toString();
    ({GameText enter, GameText? server, GameText? change})? entry(
      List<GameText> items,
    ) {
      if (_hasLabels(items, ['Danh sách Server'])) return null;
      final enter = items.where((item) => normalize(item.text) == 'vào game').singleOrNull;
      if (enter == null) return null;
      bool onServerBar(GameText item) =>
          item.y < enter.y && enter.y - item.y <= 8 * enter.height &&
          (item.x - enter.x).abs() <= 9 * enter.height;
      final server = items.where((item) => onServerBar(item) &&
          serverCode.hasMatch(normalize(item.text))).singleOrNull;
      final change = items.where((item) => onServerBar(item) &&
          item.x > enter.x &&
          RegExp(r'^đổi\s*server$').hasMatch(normalize(item.text))).singleOrNull;
      return server == null && change == null
          ? null
          : (enter: enter, server: server, change: change);
    }
    loginIssue = 'Chưa nhận diện được thanh server trên màn hình Vào Game.';
    final screen = await _waitForScreen((items) => entry(items) != null);
    final current = entry(screen);
    if (current == null) return false;
    final server = current.server;
    if (server != null && matchesProfile(server)) {
      loginIssue = 'Server đã khớp nhưng thao tác Vào Game chưa được xác nhận.';
      return gameGesture(current.enter.x, current.enter.y);
    }
    loginIssue = 'Android chưa xác nhận thao tác chạm Đổi Server.';
    final change = current.change;
    if (change != null) {
      if (!await gameGesture(change.x, change.y)) return false;
    } else if (server != null) {
      // On this screen the control is on the right side of the server bar.
      final x = current.enter.x + 1.75 * (current.enter.y - server.y);
      if (!await gameGesture(x, server.y)) return false;
    }

    loginIssue = 'Đã chạm Đổi Server nhưng chưa nhận diện được danh sách server.';
    final tabs = await _waitForLabels(['Danh sách Server', 'Server của tôi']);
    if (tabs.isEmpty) return false;
    loginIssue = 'Không mở được thẻ Server của tôi.';
    if (!await tapRecognizedText(tabs, 'Server của tôi')) return false;

    loginIssue = 'Chưa thấy server của hồ sơ trong danh sách Server của tôi.';
    final list = await _waitForScreen((items) =>
        _hasLabels(items, ['Danh sách Server', 'Server của tôi']) &&
        items.any(matchesProfile));
    final rows = list.where(matchesProfile);
    if (cancelled || rows.length != 1) return false;

    final row = rows.single;
    final character = profile.character.trim();
    if (character.isNotEmpty) {
      final nameMatches = list.where((item) =>
          item.text.trim() == character &&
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
      return server != null && matchesProfile(server);
    });
    final enter = entry(verified)?.enter;
    return enter != null && await gameGesture(enter.x, enter.y);
  }

  bool _hasLabels(
    List<GameText> screen,
    List<String> labels, {
    bool Function(String, String)? matches,
  }) {
    final recognized = screen.map((item) => normalize(item.text)).toSet();
    return labels.every((label) {
      final target = normalize(label);
      return matches == null ? recognized.contains(target) :
          recognized.any((item) => matches(item, target));
    });
  }

  Future<List<GameText>> _waitForLabels(
    List<String> labels, {
    bool Function(String, String)? matches,
  }) => _waitForScreen((screen) => _hasLabels(screen, labels, matches: matches));

  Future<List<GameText>> _waitForScreen(
    bool Function(List<GameText>) matches, {
    void Function(PlatformException)? onScanFailed,
  }) async {
    final timer = Stopwatch()..start();
    while (!cancelled && timer.elapsed < const Duration(seconds: 12)) {
      try {
        final screen = await scan();
        if (!cancelled && matches(screen)) {
          return screen;
        }
      } on PlatformException catch (error) {
        if (error.code != 'SCAN_FAILED') rethrow;
        onScanFailed?.call(error);
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return [];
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
    final completed = await channel.invokeMethod<bool>('gameGesture', {
      'x': x,
      'y': y,
      'endX': ?endX,
      'endY': ?endY,
      'durationMs': ?durationMs,
      if (holdAtEnd) 'holdAtEnd': true,
    }).timeout(const Duration(seconds: 5));
    return !cancelled && completed == true;
  }
}
