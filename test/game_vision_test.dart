import 'dart:ui';
import 'package:auto_quan/account_profile.dart';
import 'package:auto_quan/auto_scheduler.dart';
import 'package:auto_quan/game_engine.dart';
import 'package:auto_quan/game_image_matcher.dart';
import 'package:auto_quan/game_vision.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _NoEntryOcrEngine extends GameEngine {
  @override
  Future<List<GameText>> openAccountMenu({
    required Future<bool> Function() tapRecognizedAvatar,
    Future<bool> Function(GameText)? muteEstateNotice,
    Future<bool> Function()? recoverEstateVisually,
    Future<bool> Function()? tapEntryAccountSwitchVisually,
    Future<bool> Function()? recoverToEstate,
    bool preferQuickBackExit = false,
    int depth = 0,
  }) async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Finds the entry account switch from the layout when OCR misses it', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final screen = img.Image(width: 572, height: 1280);
    img.fillRect(screen, x1: 200, y1: 851, x2: 380, y2: 892,
        color: img.ColorRgb8(214, 186, 140));
    img.fillRect(screen, x1: 194, y1: 931, x2: 378, y2: 972,
        color: img.ColorRgb8(104, 58, 24));
    final gold = img.ColorRgb8(231, 187, 63);
    img.fillRect(screen, x1: 6, y1: 1090, x2: 116, y2: 1103, color: gold);
    var taps = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return img.encodePng(screen);
      expect(call.method, 'gameGesture');
      expect(call.arguments['x'], closeTo(60, 2));
      expect(call.arguments['y'], closeTo(1097, 2));
      taps++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    expect(await GameEngine().tapEntryAccountSwitchVisually(), isFalse);
    img.fillRect(screen, x1: 455, y1: 1090, x2: 568, y2: 1103, color: gold);
    expect(await GameEngine().tapEntryAccountSwitchVisually(), isTrue);
    expect(taps, 1);
  });

  test('Scrolls an open saved-account list with a single recognized timestamp', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var swiped = false;
    var selected = false;
    Map<String, Object> label(String text, int left, int right, int y) => {
      'text': text, 'left': left, 'right': right,
      'top': y - 10, 'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return [
          label('Đăng nhập tài khoản game', 115, 457, 426),
          label(swiped ? 'test-profile' : 'another', 108, 230, 725),
          label('Thời gian đăng nhập 1 giờ trước', 108, 390, 757),
        ];
      }
      expect(call.method, 'gameGesture');
      if (!swiped) {
        expect(call.arguments['x'], closeTo(212, 2));
        expect(call.arguments['y'], closeTo(838, 2));
        expect(call.arguments['endY'], closeTo(649, 2));
        swiped = true;
      } else {
        expect(call.arguments['endY'], isNull);
        selected = true;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    expect(await GameEngine().selectSavedAccount(
      const AccountProfile(username: 'test-profile', server: 1),
    ), isTrue);
    expect(selected, isTrue);
  });

  test('Locates the estate avatar from two fixed controls without OCR', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final frame = img.Image(width: 720, height: 1610);
    for (final (name, x, y) in [
      ('estate_exit', 611, 110),
      ('estate_tab', 126, 1525),
    ]) {
      final bytes = await rootBundle.load('assets/game_vision/$name.png');
      final patch = img.decodePng(bytes.buffer.asUint8List(
        bytes.offsetInBytes, bytes.lengthInBytes,
      ))!;
      img.compositeImage(frame, patch, dstX: x, dstY: y);
    }
    var tapped = false;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return img.encodePng(frame);
      expect(call.method, 'gameGesture');
      expect(call.arguments['x'], closeTo(68, 2));
      expect(call.arguments['y'], closeTo(217, 3));
      tapped = true;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    expect(await GameEngine().tapEstateAvatar(), isTrue);
    expect(tapped, isTrue);
  });

  test('Uses the estate header to locate an avatar with a different portrait', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var tapped = false;
    Map<String, Object> label(String text, int right, int y) => {
      'text': text, 'left': right - 70, 'right': right,
      'top': y - 10, 'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'captureGame':
          return img.encodePng(img.Image(width: 572, height: 1280));
        case 'scanGame':
          return [label('Xuất Phủ', 570, 108), label('Phủ Trạch', 160, 1265)];
        case 'gameGesture':
          expect(call.arguments['x'], closeTo(54, 1));
          expect(call.arguments['y'], closeTo(176, 1));
          tapped = true;
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    expect(await GameEngine().tapEstateAvatar(), isTrue);
    expect(tapped, isTrue);
  });

  test('Closes two queued estate notices before trying to open the avatar', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var dismissed = 0;
    var muted = 0;
    var avatarReached = false;
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40, 'right': x + 40, 'top': y - 12, 'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return [
          if (dismissed < 2) label('Xuất Phủ', 529, 109),
          label('Phủ Trạch', 130, 1260),
          label('Môn Khách', 52, 1260),
          label('Kinh Thành', 216, 1260),
          if (dismissed >= 2) label('Sư gia', 90, 820),
          if (dismissed < 2) ...[
            if (dismissed == 0) label('Thông Báo', 285, 238),
            label('Hoạt Động Đặc Biệt', 283, 290),
            label('Hôm nay không nhắc lại', 450, 1107),
          ],
        ];
      }
      expect(call.method, 'gameGesture');
      expect(muted, dismissed + 1);
      expect(call.arguments['x'], 529);
      expect(call.arguments['y'], closeTo(302, 2));
      dismissed++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    await GameEngine().openAccountMenu(muteEstateNotice: (label) async {
      expect(label.text, 'Hôm nay không nhắc lại');
      muted++;
      return true;
    }, tapRecognizedAvatar: () async {
      expect(dismissed, 2);
      avatarReached = true;
      return false;
    });
    expect(avatarReached, isTrue);
  });

  test('Opens the server list when OCR merges a different server and its control', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final taps = <Object?>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40, 'right': x + 40, 'top': y - 12, 'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return switch (taps.length) {
          0 => [label('VNM-S561 Đổi Server', 335, 874), label('Vào Game', 286, 950)],
          1 => [label('Danh sách Server', 286, 300), label('Server của tôi', 180, 370)],
          2 => [label('Danh sách Server', 286, 300), label('Server của tôi', 180, 370),
                label('VNM-S563', 350, 500)],
          _ => [label('VNM-S563', 286, 874), label('Vào Game', 286, 950)],
        };
      }
      expect(call.method, 'gameGesture');
      if (taps.isEmpty) expect(call.arguments['x'], 419);
      taps.add(call.arguments['y']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    expect(await GameEngine().selectServerAndEnter(
      const AccountProfile(username: 'test-profile', server: 563),
    ), isTrue);
    expect(taps, [874, 370, 500, 950]);
  });

  test('Enters directly when the displayed server matches the saved profile', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final taps = <Object?>[];
    Map<String, Object> label(String text, int x, int y) => {
      'text': text,
      'left': x - 40, 'right': x + 40, 'top': y - 12, 'bottom': y + 12,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'scanGame') {
        return [label('VNM-S561 Đổi Server', 335, 874),
                label('Vào Game', 286, 950)];
      }
      expect(call.method, 'gameGesture');
      taps.add(call.arguments['y']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    expect(await GameEngine().selectServerAndEnter(
      const AccountProfile(username: 'test-profile', server: 561),
    ), isTrue);
    expect(taps, [950]);
  });

  test('Entry OCR timeout still attempts visual verification of the form', () async {
    var attempted = false;
    await _NoEntryOcrEngine().loginSavedProfile(
      const AccountProfile(username: 'test-profile', server: 1),
      tapAvatar: () async => fail('No OCR match for the estate'),
      tapGameLoginButton: (_) async => fail('No OCR match for the picker'),
      tapSavedAccountsArrow: (labels) async {
        expect(labels, isEmpty);
        attempted = true;
        return false;
      },
      closePlayerSettings: () async => fail('Form verification did not pass'),
      tapGameBack: () async => fail('Form verification did not pass'),
    );
    expect(attempted, isTrue);
  });

  for (final opensForm in [false, true]) {
    test('Entry screen accepts ${opensForm ? 'the form' : 'the picker'} '
        'and reaches the saved accounts arrow', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var opened = false;
      var formOpened = opensForm;
      var arrowReached = false;
      Map<String, Object> label(String text, int x, int y) => {
        'text': text,
        'left': x - 20,
        'top': y - 10,
        'right': x + 20,
        'bottom': y + 10,
      };
      messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
        switch (call.method) {
          case 'scanGame':
            return opened
                ? [
                    if (formOpened) ...[
                      if (opensForm)
                        label('Đăng nhập tài khoản game', 286, 428),
                      label('Quên mật khẩu', 405, 729),
                    ] else ...[
                      label('G Đăng nhập Google', 280, 710),
                    ],
                  ]
                : [
                    label('Vào Game', 285, 950),
                    label('Đổi Server', 420, 874),
                    label('Liên hệ CSKH', 510, 1098),
                  ];
          case 'gameGesture':
            expect(call.arguments['x'], 60);
            expect(call.arguments['y'], 1098);
            opened = true;
            return true;
          default:
            throw StateError(call.method);
        }
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(GameEngine.channel, null),
      );

      final outcome = await GameEngine().loginSavedProfile(
        const AccountProfile(username: 'test-account', server: 1),
        tapAvatar: () async => fail('Already on the game entry page'),
        tapGameLoginButton: (labels) async {
          expect(opensForm, isFalse);
          expect(labels.single.text, 'G Đăng nhập Google');
          formOpened = true;
          return true;
        },
        tapSavedAccountsArrow: (labels) async {
          expect(labels.last.text, 'Quên mật khẩu');
          arrowReached = true;
          return false;
        },
        closePlayerSettings: () async => fail('Login is not complete'),
        tapGameBack: () async => fail('Login is not complete'),
      );
      expect(opened, isTrue);
      expect(arrowReached, isTrue);
      expect(outcome, TaskOutcome.uncertain);
    });
  }

  test('Game login verifies cyan to the left of the last-used badge', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var taps = 0;
    var cyan = false;
    var obscured = false;

    Map<String, Object> label(String text, int y) => {
      'text': text,
      'left': 60,
      'top': y,
      'right': 140,
      'bottom': y + 20,
    };

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'scanGame':
          return [
            if (!obscured) label('Đăng nhập tài khoản yun', 40),
            label('f Đăng nhập Facebook', 80),
            label('G Đăng nhập Google', 120),
          ];
        case 'captureGame':
          final screen = img.Image(width: 200, height: 180);
          img.fill(screen, color: img.ColorRgb8(55, 112, 220));
          if (cyan) {
            img.fillRect(screen, x1: 20, y1: 34, x2: 176, y2: 66,
                color: img.ColorRgb8(82, 164, 199));
          }
          if (obscured) {
            img.fillRect(screen, x1: 110, y1: 34, x2: 185, y2: 66,
                color: img.ColorRgb8(250, 145, 37));
          }
          return img.encodePng(screen);
        case 'gameGesture':
          expect(call.arguments['x'], 64);
          expect(call.arguments['y'], 50);
          taps++;
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    expect(await engine.tapGameLoginChoice(await engine.scan()), isFalse);
    expect(taps, 0);

    cyan = true;
    expect(await engine.tapGameLoginChoice(await engine.scan()), isTrue);
    expect(taps, 1);

    obscured = true;
    expect(await engine.tapGameLoginChoice(await engine.scan()), isTrue);
    expect(taps, 2);
  });

  test('Google alone can locate the login button when all three rows match', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final screen = img.Image(width: 572, height: 900);
    final google = GameText.fromMap({
      'text': 'Đăng nhập Google',
      'left': 212, 'right': 409, 'top': 700, 'bottom': 724,
    });
    img.fillRect(screen, x1: 86, y1: 521, x2: 476, y2: 584,
        color: img.ColorRgb8(82, 164, 199));
    img.fillRect(screen, x1: 86, y1: 680, x2: 476, y2: 744,
        color: img.ColorRgb8(255, 255, 255));
    var taps = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'captureGame':
          return img.encodePng(screen);
        case 'gameGesture':
          expect(call.arguments['x'], closeTo(238, 1));
          expect(call.arguments['y'], closeTo(552, 1));
          taps++;
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    expect(await engine.tapGameLoginChoice([google]), isFalse);
    expect(taps, 0);
    img.fillRect(screen, x1: 86, y1: 600, x2: 476, y2: 664,
        color: img.ColorRgb8(55, 112, 220));
    expect(await engine.tapGameLoginChoice([google]), isTrue);
    expect(taps, 1);
  });

  test('Missing form labels require visual matches of the arrow and submit button', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final data = await rootBundle.load('assets/game_vision/saved_accounts_arrow.png');
    final arrow = img.decodePng(data.buffer.asUint8List(
      data.offsetInBytes, data.lengthInBytes,
    ))!;
    final screen = img.Image(width: 720, height: 1600);
    final recovery = GameText.fromMap({
      'text': 'Quên mật khẩu',
      'left': 390, 'right': 610, 'top': 890, 'bottom': 925,
    });
    var taps = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'captureGame':
          return img.encodePng(screen);
        case 'gameGesture':
          expect(call.arguments['x'], 550 + arrow.width / 2);
          expect(call.arguments['y'], 690 + arrow.height / 2);
          taps++;
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    expect(await engine.tapSavedAccountsArrow([recovery]), isFalse);
    expect(taps, 0);
    img.compositeImage(screen, arrow, dstX: 550, dstY: 690);
    expect(await engine.tapSavedAccountsArrow([recovery]), isTrue);
    expect(taps, 1);
    expect(await engine.tapSavedAccountsArrow([]), isFalse);
    img.fillRect(screen, x1: 100, y1: 1000, x2: 610, y2: 1080,
        color: img.ColorRgb8(82, 164, 199));
    expect(await engine.tapSavedAccountsArrow([]), isTrue);
    expect(taps, 2);
  });

  test('Recognizes the downward arrow shape at the HONOR proportions', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final screen = img.Image(width: 572, height: 1280);
    img.fill(screen, color: img.ColorRgb8(255, 255, 255));
    img.fillRect(screen, x1: 80, y1: 802, x2: 492, y2: 866,
        color: img.ColorRgb8(82, 164, 199));
    var taps = 0;
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'captureGame':
          return img.encodePng(screen);
        case 'gameGesture':
          expect(call.arguments['x'], closeTo(taps == 0 ? 442 : 286, 3));
          expect(call.arguments['y'], closeTo(taps == 0 ? 566 : 835, 3));
          taps++;
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    expect(await engine.tapSavedAccountsArrow([]), isFalse);
    final gray = img.ColorRgb8(128, 134, 137);
    img.drawLine(screen, x1: 436, y1: 563, x2: 442, y2: 569, color: gray);
    img.drawLine(screen, x1: 442, y1: 569, x2: 448, y2: 563, color: gray);
    expect(await engine.tapSavedAccountsArrow([]), isTrue);
    expect(taps, 1);
    GameText usernameAt(int y) => GameText.fromMap({
      'text': 'test-profile',
      'left': 175, 'right': 250, 'top': y - 10, 'bottom': y + 10,
    });
    expect(await engine.tapVerifiedVisualSubmit(usernameAt(640)), isFalse);
    expect(await engine.tapVerifiedVisualSubmit(usernameAt(567)), isTrue);
    expect(taps, 2);
  });

  test('Starts from an open account list without pressing the arrow again', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var selectedRow = false;
    Map<String, Object> label(String text, int y) => {
      'text': text, 'left': 108, 'right': 200,
      'top': y - 10, 'bottom': y + 10,
    };
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'scanGame':
          return [
            label('target1', 635),
            label('Thời gian đăng nhập Vừa xong', 670),
            label('Thời gian đăng nhập 30 phút trước', 760),
          ];
        case 'gameGesture':
          expect(call.arguments['x'], 154);
          expect(call.arguments['y'], 635);
          selectedRow = true;
          return false;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    await GameEngine().loginSavedProfile(
      const AccountProfile(username: 'target1', server: 1),
      tapAvatar: () async => fail('Already on the saved account list'),
      tapGameLoginButton: (_) async => fail('Already on the saved account list'),
      tapSavedAccountsArrow: (_) async => fail('The list is already open'),
      closePlayerSettings: () async => fail('Login is not complete'),
      tapGameBack: () async => fail('Login is not complete'),
    );
    expect(selectedRow, isTrue);
  });

  for (final reachesEnd in [false, true]) {
    test(reachesEnd
        ? 'Stops when the saved account list no longer moves'
        : 'Scrolls past eight swipes before selecting the exact account row', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var scrolls = 0;
      var selected = false;
      Map<String, Object> label(String text, int x, int y, int width) => {
        'text': text, 'left': x, 'right': x + width,
        'top': y - 10, 'bottom': y + 10,
      };
      messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
        switch (call.method) {
          case 'scanGame':
            return [
              label('target1', 175, 568, 90),
              label(reachesEnd ? 'another' : 'another$scrolls', 108, 634, 90),
              if (reachesEnd || scrolls != 1)
                label('Thời gian đăng nhập Vừa xong', 108, 669, 280),
              label(!reachesEnd && scrolls == 10 ? 'target1' : 'target10', 108, 725, 90),
              label('Thời gian đăng nhập 30 phút trước', 108, 760, 310),
            ];
          case 'gameGesture':
            if (reachesEnd || scrolls < 10) {
              expect(call.arguments['x'], 248);
              if (reachesEnd && scrolls >= 2) {
                // After hitting the bottom (2 unchanged swipes), v1.0.91 reverses upward once.
                expect(call.arguments['y'], 669);
                expect(call.arguments['endY'], 760);
              } else {
                expect(call.arguments['y'], 760);
                expect(call.arguments['endY'], 669);
              }
              scrolls++;
            } else {
              expect(call.arguments['x'], 153);
              expect(call.arguments['y'], 725);
              expect(call.arguments['endY'], isNull);
              selected = true;
            }
            return true;
          default:
            throw StateError(call.method);
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
      expect(await GameEngine().selectSavedAccount(
        const AccountProfile(username: 'target1', server: 1),
      ), !reachesEnd);
      expect(scrolls, reachesEnd ? 4 : 10);
      expect(selected, !reachesEnd);
    });
  }

  test('Account form submits the foreground button over matching background text', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final taps = <Object?>[];
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      expect(call.method, 'gameGesture');
      taps.add(call.arguments['y']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));
    GameText label(String text, int x, int y) => GameText.fromMap({
      'text': text,
      'left': x - 40,
      'right': x + 40,
      'top': y - 12,
      'bottom': y + 12,
    });

    expect(await GameEngine().tapAccountFormSubmit([
      label('Quên mật khẩu', 405, 729),
      label('Đăng nhập', 286, 950),
      label('Đăng nhập', 286, 834),
    ]), isTrue);
    expect(taps, [834]);
  });

  test('recoverEstateVisually taps empty sky to clear dark overlay after Thông Báo closes', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var captures = 0;
    double? tappedX;
    double? tappedY;
    List<int> makeDarkFrame() {
      final frame = img.Image(width: 120, height: 260);
      img.fill(frame, color: img.ColorRgb8(28, 28, 28));
      return img.encodePng(frame);
    }

    List<int> makeEstateFrame() {
      final frame = img.Image(width: 120, height: 260);
      img.fill(frame, color: img.ColorRgb8(120, 175, 220));
      final goldY = (0.078 * frame.height).floor();
      for (final xf in [0.88, 0.90, 0.94, 0.97]) {
        frame.setPixelRgb((xf * frame.width).floor(), goldY, 200, 160, 80);
      }
      final tabY = (0.95 * frame.height).floor();
      for (final xf in [0.165, 0.18, 0.235, 0.285]) {
        frame.setPixelRgb((xf * frame.width).floor(), tabY, 140, 60, 60);
      }
      return img.encodePng(frame);
    }

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      switch (call.method) {
        case 'captureGame':
          captures++;
          return captures == 1 ? makeDarkFrame() : makeEstateFrame();
        case 'gameGesture':
          tappedX = (call.arguments['x'] as num).toDouble();
          tappedY = (call.arguments['y'] as num).toDouble();
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    engine.loginIssue = 'Đã tích ô nhưng chưa đóng được hộp Thông Báo.';
    final recovered = await engine.recoverEstateVisually();
    expect(recovered, isTrue);
    expect(engine.loginIssue, isNull);
    expect(captures, 2);
    expect(tappedX, closeTo(66, 2));
    expect(tappedY, closeTo(96.2, 2));
  });

  test('GameImageMatcher matches white-bg saved_accounts_arrow.png on white 1080p screen with ±2px refinement', () async {
    final data = await rootBundle.load('assets/game_vision/saved_accounts_arrow.png');
    final arrow720 = img.decodePng(data.buffer.asUint8List(
      data.offsetInBytes, data.lengthInBytes,
    ))!;
    // Scale template 1.5x to simulate 1080p and composite onto an odd pixel (799, 981) on pure white!
    final arrow1080 = img.copyResize(
      arrow720,
      width: (arrow720.width * 1080 / 720).round(),
      interpolation: img.Interpolation.average,
    );
    final whiteScreen = img.Image(width: 1080, height: 2340);
    img.fill(whiteScreen, color: img.ColorRgb8(255, 255, 255));

    // Pure white screen with no arrow must return null.
    final noMatch = GameImageMatcher.findInImage(
      whiteScreen,
      arrow720,
      referenceScreenWidth: 720,
      searchRegion: const Rect.fromLTRB(0.66, 0.33, 0.88, 0.56),
      minimumSeparation: 0.015,
    );
    expect(noMatch, isNull);

    // Composite at odd coordinates (~0.741*1080 = 799, ~0.42*2340 = 981) so coarse step=2 misses exact center.
    img.compositeImage(whiteScreen, arrow1080, dstX: 799, dstY: 981);
    final match = GameImageMatcher.findInImage(
      whiteScreen,
      arrow720,
      referenceScreenWidth: 720,
      searchRegion: const Rect.fromLTRB(0.66, 0.33, 0.88, 0.56),
      minimumSeparation: 0.015,
    );
    expect(match, isNotNull);
    expect(match!.x, closeTo(799 + arrow1080.width / 2, 2));
    expect(match.y, closeTo(981 + arrow1080.height / 2, 2));
  });

  test('recoverEstateVisually does not tap sky or claim notice closed on bright non-estate frame', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var taps = 0;
    final brightFrame = img.Image(width: 120, height: 260);
    img.fill(brightFrame, color: img.ColorRgb8(245, 245, 245));
    final encoded = img.encodePng(brightFrame);

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return encoded;
      if (call.method == 'gameGesture') {
        taps++;
        return true;
      }
      throw StateError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    expect(await engine.recoverEstateVisually(), isFalse);
    expect(taps, 0);
    expect(engine.loginIssue, 'Chưa xác nhận được giao diện Phủ trạch.');
  });

  test('tapSavedAccountsArrow handles merged Đăng ký Quên mật khẩu, 1080p 0.741x arrow, and clean loginIssue', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final screen = img.Image(width: 1080, height: 2340);
    img.fill(screen, color: img.ColorRgb8(255, 255, 255));
    // Draw cyan submit button at dy = 0.43 * width below arrow (y ≈ 1000 + 464 = 1464)
    img.fillRect(screen, x1: 180, y1: 1420, x2: 900, y2: 1520,
        color: img.ColorRgb8(82, 164, 199));
    // Draw downward chevron at x = 0.741 * 1080 = 800, y = 1000, arm = 11
    final gray = img.ColorRgb8(130, 134, 138);
    img.drawLine(screen, x1: 789, y1: 995, x2: 800, y2: 1006, color: gray);
    img.drawLine(screen, x1: 800, y1: 1006, x2: 811, y2: 995, color: gray);
    final encoded = img.encodePng(screen);
    final taps = <({double x, double y})>[];

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return encoded;
      if (call.method == 'gameGesture') {
        taps.add((
          x: (call.arguments['x'] as num).toDouble(),
          y: (call.arguments['y'] as num).toDouble(),
        ));
        return true;
      }
      throw StateError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine()..loginIssue = 'Stale unrelated error.';
    // 1. Visual-only (no labels): finds chevron at 0.741*W and cyan at 0.43*W, no stale prefix.
    expect(await engine.tapSavedAccountsArrow([]), isTrue);
    expect(taps.last.x, closeTo(800, 4));
    expect(engine.loginIssue, isNot(contains('Stale unrelated error.')));

    // 2. Merged "Đăng ký Quên mật khẩu" where recovery.x <= title.x still computes right-anchored tap.
    final blankWhite = img.Image(width: 1080, height: 2340);
    img.fill(blankWhite, color: img.ColorRgb8(255, 255, 255));
    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return img.encodePng(blankWhite);
      if (call.method == 'gameGesture') {
        taps.add((
          x: (call.arguments['x'] as num).toDouble(),
          y: (call.arguments['y'] as num).toDouble(),
        ));
        return true;
      }
      throw StateError(call.method);
    });
    final mergedLabels = [
      GameText.fromMap({'text': 'Đăng nhập tài khoản game', 'left': 260, 'right': 820, 'top': 720, 'bottom': 770}),
      GameText.fromMap({'text': 'Đăng ký Quên mật khẩu', 'left': 180, 'right': 880, 'top': 1260, 'bottom': 1300}),
    ];
    expect(await engine.tapSavedAccountsArrow(mergedLabels), isTrue);
    expect(taps.last.x, inInclusiveRange(760, 840));
  });

  test('tapGameLoginChoice taps cyan-verified directGameBtn when Google OCR is missing', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final screen = img.Image(width: 200, height: 180);
    img.fill(screen, color: img.ColorRgb8(55, 112, 220));
    img.fillRect(screen, x1: 20, y1: 34, x2: 176, y2: 66,
        color: img.ColorRgb8(82, 164, 199));
    var tapped = false;

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return img.encodePng(screen);
      if (call.method == 'gameGesture') {
        expect(call.arguments['y'], closeTo(50, 2));
        tapped = true;
        return true;
      }
      throw StateError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final labels = [
      GameText.fromMap({'text': 'Đăng nhập tài khoản game', 'left': 60, 'right': 140, 'top': 40, 'bottom': 60}),
      GameText.fromMap({'text': 'Đăng nhập Facebook', 'left': 60, 'right': 140, 'top': 80, 'bottom': 100}),
    ];
    expect(await GameEngine().tapGameLoginChoice(labels), isTrue);
    expect(tapped, isTrue);
  });

  test('tapEstateAvatar falls back to Phẩm/Thể Lực or footer when Xuất Phủ is missed', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    double? tapX;
    double? tapY;
    final blank = img.encodePng(img.Image(width: 720, height: 1600));

    messenger.setMockMethodCallHandler(GameEngine.channel, (call) async {
      if (call.method == 'captureGame') return blank;
      if (call.method == 'scanGame') {
        return [
          {'text': 'Chính Thất Phẩm', 'left': 150, 'right': 360, 'top': 140, 'bottom': 170},
          {'text': 'Môn Khách', 'left': 20, 'right': 130, 'top': 1530, 'bottom': 1570},
          {'text': 'Phủ Trạch', 'left': 150, 'right': 280, 'top': 1530, 'bottom': 1570},
        ];
      }
      if (call.method == 'gameGesture') {
        tapX = (call.arguments['x'] as num).toDouble();
        tapY = (call.arguments['y'] as num).toDouble();
        return true;
      }
      throw StateError(call.method);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    expect(await GameEngine().tapEstateAvatar(), isTrue);
    expect(tapX, inInclusiveRange(720 * 0.08, 720 * 0.115));
    expect(tapY, closeTo(155, 5));
  });
}
