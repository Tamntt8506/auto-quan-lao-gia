import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'game_engine.dart';
import 'game_image_matcher.dart';

extension GameVision on GameEngine {
  Future<Uint8List?> capture() async {
    if (cancelled) return null;

    return await GameEngine.channel
        .invokeMethod<Uint8List>('captureGame')
        .timeout(const Duration(seconds: 15));
  }

  Future<bool> tapImage(String asset) async {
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
    );

    if (match == null || cancelled) return false;

    return await GameEngine.channel.invokeMethod<bool>(
      'tap',
      {'x': match.x, 'y': match.y},
    ) ?? false;
  }
}
