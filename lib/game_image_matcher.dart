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

    // Detect near-white background templates (e.g. saved_accounts_arrow.png is
    // ~86% pure white), where unweighted SAD lets blank white regions score
    // ~0.94 and poison `second`, rejecting valid chevron matches.
    var totalPixels = 0;
    var whitePixels = 0;
    for (int j = 0; j < h; j++) {
      for (int i = 0; i < w; i++) {
        totalPixels++;
        final b = template.getPixel(i, j);
        if (b.r > 240 && b.g > 240 && b.b > 240) {
          whitePixels++;
        }
      }
    }
    final isWhiteBgTemplate = totalPixels > 0 &&
        whitePixels / totalPixels > 0.60 &&
        whitePixels < totalPixels;

    // Use fine template sampling for small/white-bg templates so thin 2px
    // strokes are never skipped.
    final step = isWhiteBgTemplate && math.min(w, h) <= 48
        ? 1
        : math.max(1, math.min(w, h) ~/ 12);

    // Pre-extract template sample offsets, RGB channels, and weights.
    // Put foreground samples FIRST on white-bg templates so blank white/black
    // regions prune within the first few pixels.
    final fgDx = <int>[];
    final fgDy = <int>[];
    final fgR = <int>[];
    final fgG = <int>[];
    final fgB = <int>[];
    final bgDx = <int>[];
    final bgDy = <int>[];
    final bgR = <int>[];
    final bgG = <int>[];
    final bgB = <int>[];

    for (int j = 0; j < h; j += step) {
      for (int i = 0; i < w; i += step) {
        final b = template.getPixel(i, j);
        final r = b.r.toInt();
        final g = b.g.toInt();
        final bl = b.b.toInt();
        final nearWhite = r > 240 && g > 240 && bl > 240;
        if (isWhiteBgTemplate && !nearWhite) {
          fgDx.add(i);
          fgDy.add(j);
          fgR.add(r);
          fgG.add(g);
          fgB.add(bl);
        } else {
          bgDx.add(i);
          bgDy.add(j);
          bgR.add(r);
          bgG.add(g);
          bgB.add(bl);
        }
      }
    }
    final useFgWeighting = isWhiteBgTemplate && fgDx.isNotEmpty && bgDx.isNotEmpty;
    // Give foreground stroke pixels ~75% of total weight so pure blank white
    // regions score far below real chevron matches.
    final fgWeight = useFgWeighting
        ? ((bgDx.length / fgDx.length) * 3.0).clamp(4.0, 24.0)
        : 1.0;

    final sampleDx = <int>[...fgDx, ...bgDx];
    final sampleDy = <int>[...fgDy, ...bgDy];
    final sampleR = <int>[...fgR, ...bgR];
    final sampleG = <int>[...fgG, ...bgG];
    final sampleB = <int>[...fgB, ...bgB];
    final sampleW = <double>[
      for (var k = 0; k < fgDx.length; k++) fgWeight,
      for (var k = 0; k < bgDx.length; k++) 1.0,
    ];
    final sampleCount = sampleDx.length;
    if (sampleCount == 0) return null;

    var totalWeight = 0.0;
    for (final wt in sampleW) {
      totalWeight += wt;
    }
    final maxScale = totalWeight * 765.0;
    // Any position scoring strictly below (threshold - minimumSeparation) can
    // neither become `best >= threshold` nor disqualify `best` via separation.
    final minRelevantScore = math.max(0.0, threshold - minimumSeparation);
    final maxAllowedError = (1.0 - minRelevantScore) * maxScale + 1e-6;

    double evaluateAt(int x, int y, double errorCap) {
      double error = 0;
      for (int k = 0; k < sampleCount; k++) {
        final a = screen.getPixel(x + sampleDx[k], y + sampleDy[k]);
        final diff = (a.r - sampleR[k]).abs() +
            (a.g - sampleG[k]).abs() +
            (a.b - sampleB[k]).abs();
        error += diff * sampleW[k];
        if (error > errorCap) {
          return -1;
        }
      }
      return 1 - error / maxScale;
    }

    final nmsRadius = math.max(w, h);
    final bucketSize = math.max(1, nmsRadius ~/ 2);
    final buckets = <int, ({int x, int y, double score})>{};

    void recordCandidate(int x, int y, double score) {
      final key = (y ~/ bucketSize) * 100003 + (x ~/ bucketSize);
      final prev = buckets[key];
      if (prev == null || score > prev.score) {
        buckets[key] = (x: x, y: y, score: score);
      }
    }

    if (searchStep == 1) {
      for (var y = minY; y <= maxY; y++) {
        for (var x = minX; x <= maxX; x++) {
          final score = evaluateAt(x, y, maxAllowedError);
          if (score >= minRelevantScore) {
            recordCandidate(x, y, score);
          }
        }
      }
    } else {
      // Relax coarse pruning floor when searchStep > 1 so thin 2px strokes
      // misaligned by 1px on FHD+ screens still enter local ±2px refinement.
      final coarseMinScore = useFgWeighting
          ? math.max(0.55, minRelevantScore - 0.25)
          : math.max(0.0, minRelevantScore - 0.08);
      final coarseMaxError = (1.0 - coarseMinScore) * maxScale + 1e-6;
      final coarseBuckets = <int, ({int x, int y, double score})>{};

      for (var y = minY; y <= maxY; y += searchStep) {
        for (var x = minX; x <= maxX; x += searchStep) {
          final score = evaluateAt(x, y, coarseMaxError);
          if (score >= coarseMinScore) {
            final key = (y ~/ bucketSize) * 100003 + (x ~/ bucketSize);
            final prev = coarseBuckets[key];
            if (prev == null || score > prev.score) {
              coarseBuckets[key] = (x: x, y: y, score: score);
            }
            if (score >= minRelevantScore) {
              recordCandidate(x, y, score);
            }
          }
        }
      }

      // Fine ±2px refinement (searchStep = 1) around top coarse peaks.
      final topCoarse = coarseBuckets.values.toList()
        ..sort((a, b) => b.score.compareTo(a.score));
      final refineCount = math.min(16, topCoarse.length);
      final refineRadius = math.max(2, searchStep);
      final visitedFine = <int>{};
      for (var i = 0; i < refineCount; i++) {
        final peak = topCoarse[i];
        final fyMin = math.max(minY, peak.y - refineRadius);
        final fyMax = math.min(maxY, peak.y + refineRadius);
        final fxMin = math.max(minX, peak.x - refineRadius);
        final fxMax = math.min(maxX, peak.x + refineRadius);
        for (var fy = fyMin; fy <= fyMax; fy++) {
          for (var fx = fxMin; fx <= fxMax; fx++) {
            final fKey = fy * 100003 + fx;
            if (!visitedFine.add(fKey)) continue;
            final score = evaluateAt(fx, fy, maxAllowedError);
            if (score >= minRelevantScore) {
              recordCandidate(fx, fy, score);
            }
          }
        }
      }
    }

    if (buckets.isEmpty) return null;

    ({int x, int y, double score})? bestCand;
    for (final cand in buckets.values) {
      if (bestCand == null || cand.score > bestCand.score) {
        bestCand = cand;
      }
    }
    if (bestCand == null || bestCand.score < threshold) return null;

    double second = 0;
    for (final cand in buckets.values) {
      if ((cand.x - bestCand.x).abs() >= nmsRadius ||
          (cand.y - bestCand.y).abs() >= nmsRadius) {
        if (cand.score > second) {
          second = cand.score;
        }
      }
    }

    if (bestCand.score - second < minimumSeparation) {
      return null;
    }

    return ImageMatch(bestCand.x + w / 2, bestCand.y + h / 2, bestCand.score);
  }
}
