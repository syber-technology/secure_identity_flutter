import 'dart:math' as math;
import 'dart:typed_data';

/// Local guidance only, not authenticity or identity assurance. Regions follow
/// the supported Sudanese document guides. Original capture bytes are untouched.
enum DocumentQualityIssue { unavailable, resolution, dark, reflection, portrait, focus, motion }

class DocumentQualityReading {
  final DocumentQualityIssue? issue;
  final List<double> signature;
  const DocumentQualityReading(this.issue, [this.signature = const []]);
}

/// Uses display-oriented, normalized [guide] coordinates (left, top, width,
/// height). RGBA/BGRA and padded Y planes are supported without byte confusion.
DocumentQualityReading analyzeDocumentFrameQuality({
  required Uint8List bytes,
  required int width,
  required int height,
  required int rowStride,
  int? pixelStride,
  int quarterTurns = 0,
  bool bgra = false,
  bool rgba = false,
  bool card = false,
  bool hasPortrait = true,
  List<double> guide = const [.07, .30, .86, .40],
}) {
  // iOS BGRA planes can omit bytesPerPixel. Packed color format, not optional
  // plane metadata, defines their four-byte pixel stride. Y planes may be padded.
  pixelStride = bgra || rgba ? 4 : (pixelStride ?? 1);
  const unavailable = DocumentQualityReading(DocumentQualityIssue.unavailable);
  if (width < 32 || height < 24 || rowStride < width * pixelStride ||
      pixelStride < 1 || bytes.length < (height - 1) * rowStride + width * pixelStride ||
      guide.length != 4 || guide.any((v) => !v.isFinite) ||
      guide[0] < 0 || guide[1] < 0 || guide[2] <= 0 || guide[3] <= 0 ||
      guide[0] + guide[2] > 1.001 || guide[1] + guide[3] > 1.001) return unavailable;
  if ((bgra || rgba) && pixelStride < 4) return unavailable;
  final turns = quarterTurns % 4;
  final dw = turns.isOdd ? height : width;
  final dh = turns.isOdd ? width : height;
  if (dw * guide[2] < 280 || dh * guide[3] < 170) {
    return const DocumentQualityReading(DocumentQualityIssue.resolution);
  }
  const w = 360;
  final h = (w / (card ? 1.586 : 1.42)).round();
  final gray = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final dx = ((guide[0] + (x + .5) / w * guide[2]) * dw).floor().clamp(0, dw - 1);
      final dy = ((guide[1] + (y + .5) / h * guide[3]) * dh).floor().clamp(0, dh - 1);
      final (rx, ry) = switch (turns) {
        1 => (dy, height - 1 - dx),
        2 => (width - 1 - dx, height - 1 - dy),
        3 => (width - 1 - dy, dx),
        _ => (dx, dy),
      };
      final i = ry * rowStride + rx * pixelStride;
      gray[y * w + x] = bgra
          ? (.114 * bytes[i] + .587 * bytes[i + 1] + .299 * bytes[i + 2]).round()
          : rgba ? (.299 * bytes[i] + .587 * bytes[i + 1] + .114 * bytes[i + 2]).round()
          : bytes[i];
    }
  }
  return analyzeDocumentLuminance(gray, w, h, card: card, hasPortrait: hasPortrait);
}

/// Thresholds mirror the Web guidance, not a validated biometric operating point.
DocumentQualityReading analyzeDocumentLuminance(Uint8List gray, int w, int h,
    {bool card = false, bool hasPortrait = true}) {
  if (w < 32 || h < 24 || gray.length != w * h) {
    return const DocumentQualityReading(DocumentQualityIssue.unavailable);
  }
  final regions = hasPortrait
      ? [[.08, .28, .23, .53], [.36, .24, .56, .48], if (!card) [.06, .83, .88, .12]]
      : [[.08, .38, .84, .22], [.06, .66, .88, .26]];
  final signature = <double>[];
  DocumentQualityIssue? issue;
  for (var r = 0; r < regions.length; r++) {
    final rect = regions[r];
    final left = (rect[0] * w).round(), top = (rect[1] * h).round();
    final right = math.min(w - 2, ((rect[0] + rect[2]) * w).round());
    final bottom = math.min(h - 2, ((rect[1] + rect[3]) * h).round());
    var sum = 0.0, squares = 0.0, gradient = 0.0;
    var count = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final i = y * w + x, v = gray[i];
        sum += v; squares += v * v;
        gradient += ((v - gray[i + 1]).abs() + (v - gray[i + w]).abs()) / 2;
        count++;
      }
    }
    final mean = sum / math.max(1, count);
    final contrast = math.sqrt(math.max(0, squares / math.max(1, count) - mean * mean));
    if (mean < 45) return const DocumentQualityReading(DocumentQualityIssue.dark);
    final tw = math.max(4, (right - left) ~/ 4);
    final th = math.max(4, (bottom - top) ~/ 4);
    final portrait = r == 0 && hasPortrait;
    var portraitEdgeHotspots = 0;
    for (var ty = top; ty + th <= bottom; ty += th) {
      for (var tx = left; tx + tw <= right; tx += tw) {
        var total = 0.0, ring = 0.0, tileSquares = 0.0, ringSquares = 0.0;
        var n = 0, rn = 0, clipped = 0;
        for (var y = math.max(top, ty - th); y < math.min(bottom, ty + th * 2); y++) {
          for (var x = math.max(left, tx - tw); x < math.min(right, tx + tw * 2); x++) {
            final v = gray[y * w + x];
            if (x >= tx && x < tx + tw && y >= ty && y < ty + th) {
              total += v; tileSquares += v * v; n++; if (v >= 245) clipped++;
            } else { ring += v; ringSquares += v * v; rn++; }
          }
        }
        final surrounding = ring / math.max(1, rn), tileMean = total / math.max(1, n);
        signature.add(tileMean);
        final tileContrast = math.sqrt(math.max(0, tileSquares / math.max(1, n) - tileMean * tileMean));
        final ringContrast = math.sqrt(math.max(0, ringSquares / math.max(1, rn) - surrounding * surrounding));
        final isInteriorPortrait = portrait && ty > top && tx > left && tx + tw * 2 <= right;
        final clippedHotspot = clipped / math.max(1, n) > .45 && tileMean >= 240 && tileContrast < 12 && tileMean - surrounding > 35;
        final interiorVeil = isInteriorPortrait && tileMean > 215 && tileMean - surrounding > 40 && tileContrast < 8 && ringContrast > 20;
        if ((clippedHotspot || interiorVeil) && (portrait || surrounding < 195)) {
          if (portrait && !isInteriorPortrait && !interiorVeil) {
            portraitEdgeHotspots++;
            if (portraitEdgeHotspots >= 2) return const DocumentQualityReading(DocumentQualityIssue.reflection);
          } else {
            return const DocumentQualityReading(DocumentQualityIssue.reflection);
          }
        }
      }
    }
    if (portrait && mean > 230 && contrast < 16) {
      return const DocumentQualityReading(DocumentQualityIssue.reflection);
    }
    if (gradient / math.max(1, count) < (portrait ? 1.6 : 2.0) || contrast < 9) {
      issue = portrait ? DocumentQualityIssue.portrait : issue ?? DocumentQualityIssue.focus;
    }
  }
  return DocumentQualityReading(issue, signature);
}

class DocumentQualityHold {
  int? _since;
  int? _lastAt;
  List<double> _previous = [];
  void reset() { _since = null; _lastAt = null; _previous = []; }
  ({DocumentQualityIssue? issue, bool ready}) update(DocumentQualityReading reading, int now) {
    var change = 0.0;
    if (_previous.isNotEmpty && _previous.length == reading.signature.length) {
      for (var i = 0; i < _previous.length; i++) { change += (_previous[i] - reading.signature[i]).abs(); }
      change /= _previous.length;
    }
    final issue = reading.issue ?? (change > 14 ? DocumentQualityIssue.motion : null);
    if (issue != null || (_lastAt != null && now - _lastAt! > 1500)) _since = null;
    _previous = reading.signature; _lastAt = now;
    if (issue == null) _since ??= now;
    return (issue: issue, ready: issue == null && now - (_since ?? now) >= 900);
  }
}
