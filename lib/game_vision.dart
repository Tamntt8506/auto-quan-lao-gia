import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'game_engine.dart';
import 'game_image_matcher.dart';

extension GameVision on GameEngine {
  Future<Uint8List?> capture() async {
    if (cancelled) return null;

    return await GameEngine.channel
        .invokeMethod<Uint8List>('captureGame')
        .timeout(const Duration(seconds: 15));
  }

  Future<bool> tapGameLoginChoice() async {
    final labels = await scan();
    final game = labels.where(
      (label) => normalize(label.text).startsWith('đăng nhập tài khoản '),
    );
    final facebook = labels.where(
      (label) => normalize(label.text).endsWith('đăng nhập facebook'),
    );
    final google = labels.where(
      (label) => normalize(label.text).endsWith('đăng nhập google'),
    );
    if (game.length != 1 || facebook.length != 1 || google.length != 1) {
      return false;
    }
    final button = game.single;
    if (button.y >= facebook.single.y || facebook.single.y >= google.single.y) {
      return false;
    }

    final bytes = await capture();
    final screen = bytes == null ? null : img.decodeImage(bytes);
    if (screen == null || cancelled || button.height <= 0) return false;

    // Sample the button fill just above and below its OCR label.
    var cyan = 0;
    for (final dy in [-0.8, 0.8]) {
      for (final dx in [-2.0, -1.0, 0.0, 1.0, 2.0]) {
        final x = (button.x + dx * button.height).round();
        final y = (button.y + dy * button.height).round();
        if (x < 0 || y < 0 || x >= screen.width || y >= screen.height) {
          return false;
        }
        final pixel = screen.getPixel(x, y);
        if (pixel.r >= 45 &&
            pixel.r <= 125 &&
            pixel.g >= 130 &&
            pixel.g <= 195 &&
            pixel.b >= 160 &&
            pixel.b - pixel.g >= 12 &&
            pixel.b - pixel.g <= 65) {
          cyan++;
        }
      }
    }

    return cyan >= 7 && await gameGesture(button.x, button.y);
  }

  Future<bool> tapImage(String asset, {int? referenceScreenWidth}) async {
    if (cancelled) return false;

    final template = await rootBundle.load(asset);
    final screen = await capture();

    if (screen == null || cancelled) return false;

    final match = GameImageMatcher.find(
      screen,
      template.buffer.asUint8List(
        template.offsetInBytes,
        template.lengthInBytes,
      ),
      referenceScreenWidth: referenceScreenWidth,
    );

    if (match == null || cancelled) return false;

    return gameGesture(match.x, match.y);
  }
}
