import 'dart:typed_data';
export 'document_capture_quality.dart';

/// Capture policy used by the passport camera.
///
/// [v1] performs cheap deterministic framing and quality checks before asking
/// ML Kit to read text. [legacy] keeps the 0.3.2 ordering for applications
/// that need an exact compatibility path.
enum PassportCaptureEngine { v1, legacy }

/// Metrics calculated from the luminance plane of one camera frame.
class PassportFrameAnalysis {
  final double glare;
  final double sharpness;
  final double edgeCoverage;
  final double centerContrast;

  const PassportFrameAnalysis({
    required this.glare,
    required this.sharpness,
    required this.edgeCoverage,
    required this.centerContrast,
  });

  bool get passesQuality => glare <= .18 && sharpness >= 7.5;
  // Edge coverage is the primary framing signal. Contrast guards against a
  // flat background without rejecting a clearly framed white passport.
  bool get passesFraming => edgeCoverage >= .12 && centerContrast >= 3;
}

/// Exposure metrics for the detected face and the surrounding camera frame.
class SelfieExposureAnalysis {
  final double faceBrightness;
  final double backgroundBrightness;
  final double faceHighlightRatio;
  final double faceShadowRatio;

  const SelfieExposureAnalysis({
    required this.faceBrightness,
    required this.backgroundBrightness,
    required this.faceHighlightRatio,
    required this.faceShadowRatio,
  });

  double get backlightDelta => backgroundBrightness - faceBrightness;

  bool get strongBacklight =>
      (backgroundBrightness >= 200 &&
          faceBrightness < 165 &&
          backlightDelta >= 65) ||
      (faceBrightness >= 225 && faceHighlightRatio >= .45) ||
      (backgroundBrightness >= 165 &&
          faceShadowRatio >= .58 &&
          backlightDelta >= 45);
}

/// Detects strong backlight, face shadows, and clipped highlights before the
/// guided liveness challenge is allowed to advance.
SelfieExposureAnalysis analyzeSelfieExposure({
  required Uint8List bytes,
  required int width,
  required int height,
  required int rowStride,
  required double faceLeft,
  required double faceTop,
  required double faceRight,
  required double faceBottom,
  int pixelStride = 1,
  int quarterTurns = 0,
  bool bgra = false,
}) {
  if (width < 16 || height < 16 || rowStride <= 0 || bytes.isEmpty) {
    return const SelfieExposureAnalysis(
      faceBrightness: 0,
      backgroundBrightness: 255,
      faceHighlightRatio: 1,
      faceShadowRatio: 1,
    );
  }

  final turns =
      quarterTurns % 4 < 0 ? (quarterTurns % 4) + 4 : quarterTurns % 4;
  final displayWidth = turns.isOdd ? height : width;
  final displayHeight = turns.isOdd ? width : height;
  final left = (faceLeft.clamp(0.0, 1.0) * displayWidth).round();
  final top = (faceTop.clamp(0.0, 1.0) * displayHeight).round();
  final right = (faceRight.clamp(0.0, 1.0) * displayWidth).round();
  final bottom = (faceBottom.clamp(0.0, 1.0) * displayHeight).round();

  (int, int) rawPoint(int x, int y) {
    return switch (turns) {
      1 => (y, height - 1 - x),
      2 => (width - 1 - x, height - 1 - y),
      3 => (width - 1 - y, x),
      _ => (x, y),
    };
  }

  int valueAt(int x, int y) {
    final point = rawPoint(
      x.clamp(0, displayWidth - 1),
      y.clamp(0, displayHeight - 1),
    );
    final index = point.$2 * rowStride + point.$1 * pixelStride;
    if (index < 0 || index >= bytes.length) return 0;
    if (bgra && index + 2 < bytes.length) {
      return (.114 * bytes[index] +
              .587 * bytes[index + 1] +
              .299 * bytes[index + 2])
          .round();
    }
    return bytes[index];
  }

  var faceSamples = 0;
  var faceTotal = 0;
  var highlights = 0;
  var shadows = 0;
  var backgroundSamples = 0;
  var backgroundTotal = 0;
  final marginX = ((right - left) * .25).round();
  final marginY = ((bottom - top) * .18).round();

  for (var y = 0; y < displayHeight; y += 6) {
    for (var x = 0; x < displayWidth; x += 6) {
      final value = valueAt(x, y);
      final insideFace = x >= left && x <= right && y >= top && y <= bottom;
      if (insideFace) {
        faceSamples++;
        faceTotal += value;
        if (value >= 245) highlights++;
        if (value <= 65) shadows++;
      } else {
        final outsideFaceMargin = x < left - marginX ||
            x > right + marginX ||
            y < top - marginY ||
            y > bottom + marginY;
        if (outsideFaceMargin) {
          backgroundSamples++;
          backgroundTotal += value;
        }
      }
    }
  }

  if (faceSamples == 0) {
    return const SelfieExposureAnalysis(
      faceBrightness: 0,
      backgroundBrightness: 255,
      faceHighlightRatio: 1,
      faceShadowRatio: 1,
    );
  }
  return SelfieExposureAnalysis(
    faceBrightness: faceTotal / faceSamples,
    backgroundBrightness:
        backgroundSamples == 0 ? faceTotal / faceSamples : backgroundTotal / backgroundSamples,
    faceHighlightRatio: highlights / faceSamples,
    faceShadowRatio: shadows / faceSamples,
  );
}

/// An allocation-free-enough, deterministic analysis of a Y/luminance plane.
///
/// The frame is sampled around the expected passport rectangle rather than
/// treating OCR bounds as the document boundary. This lets the camera respond
/// as soon as the page is framed, while OCR remains a strict final gate.
PassportFrameAnalysis analyzePassportFrame({
  required Uint8List bytes,
  required int width,
  required int height,
  required int rowStride,
  int pixelStride = 1,
  int quarterTurns = 0,
}) {
  if (width < 16 || height < 16 || rowStride <= 0 || bytes.isEmpty) {
    return const PassportFrameAnalysis(
      glare: 1,
      sharpness: 0,
      edgeCoverage: 0,
      centerContrast: 0,
    );
  }

  final turns =
      quarterTurns % 4 < 0 ? (quarterTurns % 4) + 4 : quarterTurns % 4;
  final displayWidth = turns.isOdd ? height : width;
  final displayHeight = turns.isOdd ? width : height;

  (int, int) rawPoint(int x, int y) {
    return switch (turns) {
      1 => (y, height - 1 - x),
      2 => (width - 1 - x, height - 1 - y),
      3 => (width - 1 - y, x),
      _ => (x, y),
    };
  }

  int valueAt(int x, int y) {
    final point = rawPoint(
      x.clamp(0, displayWidth - 1),
      y.clamp(0, displayHeight - 1),
    );
    final safeX = point.$1.clamp(0, width - 1);
    final safeY = point.$2.clamp(0, height - 1);
    final index = safeY * rowStride + safeX * pixelStride;
    return index >= 0 && index < bytes.length ? bytes[index] : 0;
  }

  var glareSamples = 0;
  var glarePixels = 0;
  var edgeSamples = 0;
  var edgePixels = 0;
  var centerSamples = 0;
  var centerContrast = 0.0;

  // The displayed guide is a landscape page centered in the camera preview.
  final left = (displayWidth * .08).round();
  final right = (displayWidth * .92).round();
  final top = (displayHeight * .30).round();
  final bottom = (displayHeight * .70).round();
  final edgeOffset = (displayWidth * .012).round().clamp(2, 12);

  void edgePair(int x1, int y1, int x2, int y2) {
    final difference = (valueAt(x1, y1) - valueAt(x2, y2)).abs();
    edgeSamples++;
    if (difference >= 18) edgePixels++;
  }

  for (var x = left; x <= right; x += 8) {
    edgePair(x, top, x, top - edgeOffset);
    edgePair(x, bottom, x, bottom + edgeOffset);
  }
  for (var y = top; y <= bottom; y += 8) {
    edgePair(left, y, left - edgeOffset, y);
    edgePair(right, y, right + edgeOffset, y);
  }

  // Glare is measured inside the guide, where a hotspot can hide MRZ data.
  for (var y = top + 4; y < bottom; y += 6) {
    for (var x = left + 4; x < right; x += 6) {
      final value = valueAt(x, y);
      glareSamples++;
      if (value > 245) glarePixels++;
    }
  }

  // Compare the page interior with a narrow exterior ring. This rejects a
  // uniformly lit background that happens to contain incidental edge noise.
  for (var y = top + (bottom - top) ~/ 5;
      y < bottom - (bottom - top) ~/ 5;
      y += 8) {
    for (var x = left + (right - left) ~/ 5;
        x < right - (right - left) ~/ 5;
        x += 8) {
      centerContrast += (valueAt(x, y) - valueAt(left - edgeOffset, y)).abs();
      centerSamples++;
    }
  }

  final safeGlareSamples = glareSamples == 0 ? 1 : glareSamples;
  final safeEdgeSamples = edgeSamples == 0 ? 1 : edgeSamples;
  final safeCenterSamples = centerSamples == 0 ? 1 : centerSamples;
  return PassportFrameAnalysis(
    glare: glarePixels / safeGlareSamples,
    sharpness: spatialLuminanceSharpnessForPlane(
      bytes: bytes,
      width: width,
      height: height,
      rowStride: rowStride,
      pixelStride: pixelStride,
      quarterTurns: turns,
    ),
    edgeCoverage: edgePixels / safeEdgeSamples,
    centerContrast: centerContrast / safeCenterSamples,
  );
}

double spatialLuminanceSharpnessForPlane({
  required Uint8List bytes,
  required int width,
  required int height,
  required int rowStride,
  int pixelStride = 1,
  int quarterTurns = 0,
}) {
  final turns =
      quarterTurns % 4 < 0 ? (quarterTurns % 4) + 4 : quarterTurns % 4;
  final displayWidth = turns.isOdd ? height : width;
  final displayHeight = turns.isOdd ? width : height;
  (int, int) rawPoint(int x, int y) {
    return switch (turns) {
      1 => (y, height - 1 - x),
      2 => (width - 1 - x, height - 1 - y),
      3 => (width - 1 - y, x),
      _ => (x, y),
    };
  }

  int valueAt(int x, int y) {
    final point = rawPoint(x, y);
    final index = point.$2 * rowStride + point.$1 * pixelStride;
    return index >= 0 && index < bytes.length ? bytes[index] : 0;
  }

  var samples = 0;
  var gradient = 0.0;
  for (var y = displayHeight ~/ 5; y < displayHeight * 4 ~/ 5; y += 6) {
    for (var x = displayWidth ~/ 8; x < displayWidth * 7 ~/ 8; x += 6) {
      final value = valueAt(x, y);
      final right = valueAt(x + 1, y);
      final down = valueAt(x, y + 1);
      gradient += ((value - right).abs() + (value - down).abs()) / 2;
      samples++;
    }
  }
  return samples == 0 ? 0 : gradient / samples;
}
