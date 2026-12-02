import 'package:auto_quan/game_engine.dart';
import 'package:auto_quan/game_vision.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Entry screen opens the account picker when the switch text is missed', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var opened = false;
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
              ? [label('Đăng nhập Facebook', 280, 630),
                 label('Đăng nhập Google', 280, 710)]
              : [label('Vào Game', 285, 950),
                 label('Đổi Server', 420, 874),
                 label('Liên hệ CSKH', 510, 1098)];
        case 'gameGesture':
          expect(call.arguments['x'], 60);
          expect(call.arguments['y'], 1098);
          opened = true;
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    expect(await GameEngine().openAccountMenu(
      tapRecognizedAvatar: () async => fail('Already on the game entry page'),
    ), isTrue);
    expect(opened, isTrue);
  });

  test('Game login requires both OCR labels and the cyan button', () async {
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
          img.fill(screen, color: cyan
              ? img.ColorRgb8(82, 164, 199)
              : img.ColorRgb8(55, 112, 220));
          return img.encodePng(screen);
        case 'gameGesture':
          taps++;
          return true;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(GameEngine.channel, null));

    final engine = GameEngine();
    expect(await engine.tapGameLoginChoice(), isFalse);
    expect(taps, 0);

    cyan = true;
    expect(await engine.tapGameLoginChoice(), isTrue);
    expect(taps, 1);

    obscured = true;
    expect(await engine.tapGameLoginChoice(), isTrue);
    expect(taps, 2);
  });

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
      label('Đăng nhập tài khoản game', 286, 428),
      label('Quên mật khẩu', 405, 729),
      label('Đăng nhập', 286, 950),
      label('Đăng nhập', 286, 834),
    ]), isTrue);
    expect(taps, [834]);
  });
}
