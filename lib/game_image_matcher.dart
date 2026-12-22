import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:image/image.dart' as img;

class ImageMatch {
  final double x, y, score;
  const ImageMatch(this.x, this.y, this.score);
}

class GameImageMatcher {
  static ImageMatch? find(
    Uint8List screenBytes,
    Uint8List templateBytes, {
    double threshold = 0.94,
    int? referenceScreenWidth,
    Rect? searchRegion,
    double minimumSeparation = 0.03,
  }) {
    final screen = img.decodeImage(screenBytes);
    final source = img.decodeImage(templateBytes);
    if (screen == null || source == null) return null;

    return findInImage(
      screen,
      source,
      threshold: threshold,
      referenceScreenWidth: referenceScreenWidth,
      searchRegion: searchRegion,
      minimumSeparation: minimumSeparation,
    );
  }

  static ImageMatch? findInImage(
    img.Image screen,
    img.Image source, {
    double threshold = 0.94,
    int? referenceScreenWidth,
    Rect? searchRegion,
    double minimumSeparation = 0.03,
  }) {
    if (referenceScreenWidth != null && referenceScreenWidth <= 0) {
      return null;
    }
    final template = referenceScreenWidth == null ||
            referenceScreenWidth == screen.width
        ? source
        : img.copyResize(
            source,
            width: math.max(
              1,
              (source.width * screen.width / referenceScreenWidth).round(),
            ),
            interpolation: img.Interpolation.average,
          );

    final w = template.width;
    final h = template.height;

    if (w > screen.width || h > screen.height) return null;

    final region = searchRegion ?? const Rect.fromLTRB(0, 0, 1, 1);
    final minX = (screen.width * region.left).floor().clamp(0, screen.width);
    final minY = (screen.height * region.top).floor().clamp(0, screen.height);
    final maxX = (screen.width * region.right).ceil().clamp(0, screen.width) - w;
    final maxY = (screen.height * region.bottom).ceil().clamp(0, screen.height) - h;
    if (maxX < minX || maxY < minY) return null;

    final searchStep = (searchRegion == null || screen.width >= 900) ? 2 : 1;
    final step = math.max(1, math.min(w, h) ~/ 12);

    // Pre-extract template sample offsets & RGB channels to avoid millions of
    // per-pixel allocations inside the search loop on FHD+ screens.
    final sampleDx = <int>[];
    final sampleDy = <int>[];
    final sampleR = <int>[];
    final sampleG = <int>[];
    final sampleB = <int>[];
    for (int j = 0; j < h; j += step) {
      for (int i = 0; i < w; i += step) {
        final b = template.getPixel(i, j);
        sampleDx.add(i);
        sampleDy.add(j);
        sampleR.add(b.r.toInt());
        sampleG.add(b.g.toInt());
        sampleB.add(b.b.toInt());
      }
    }
    final sampleCount = sampleDx.length;
    if (sampleCount == 0) return null;

    final maxScale = sampleCount * 765.0;
    // Any position scoring strictly below (threshold - minimumSeparation) can
    // neither become `best >= threshold` nor disqualify `best` via separation.
    final minRelevantScore = math.max(0.0, threshold - minimumSeparation);
    final maxAllowedError = (1.0 - minRelevantScore) * maxScale + 1e-6;

    double best = 0;
    double second = 0;
    int bx = 0, by = 0;

    for (var y = minY; y <= maxY; y += searchStep) {
      for (var x = minX; x <= maxX; x += searchStep) {
        double error = 0;
        var pruned = false;

        for (int k = 0; k < sampleCount; k++) {
          final a = screen.getPixel(x + sampleDx[k], y + sampleDy[k]);
          error += (a.r - sampleR[k]).abs() +
              (a.g - sampleG[k]).abs() +
              (a.b - sampleB[k]).abs();
          if (error > maxAllowedError) {
            pruned = true;
            break;
          }
        }
        if (pruned) continue;

        final score = 1 - error / maxScale;

        if (score > best) {
          if ((x - bx).abs() > w / 2 ||
              (y - by).abs() > h / 2) {
            second = math.max(second, best);
          }
          best = score;
          bx = x;
          by = y;
        } else if ((x - bx).abs() > w / 2 ||
            (y - by).abs() > h / 2) {
          second = math.max(second, score);
        }
      }
    }

    if (best < threshold || best - second < minimumSeparation) {
      return null;
    }

    return ImageMatch(bx + w / 2, by + h / 2, best);
  }
}
