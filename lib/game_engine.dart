import 'package:flutter/services.dart';

class GameText {
  final String text;
  final double x;
  final double y;

  GameText.fromMap(Map<dynamic, dynamic> m)
      : text = m['text'] as String,
        x = ((m['left'] as num) + (m['right'] as num)) / 2,
        y = ((m['top'] as num) + (m['bottom'] as num)) / 2;
}

class GameEngine {
  static const channel = MethodChannel('auto_quan/accessibility');

  bool cancelled = false;

  void stop() {
    cancelled = true;
  }

  void reset() {
    cancelled = false;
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

    final matches = items.where(
      (item) => normalize(item.text) == normalize(target),
    ).toList();

    if (cancelled || matches.length != 1) return false;

    final item = matches.single;

    return await channel.invokeMethod<bool>('tap', {
      'x': item.x,
      'y': item.y,
    }) ?? false;
  }
}
