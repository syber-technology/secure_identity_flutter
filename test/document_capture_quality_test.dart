import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/src/document_capture_quality.dart';

const width = 360, height = 254;
Uint8List fixture() => Uint8List.fromList(List.generate(width * height,
    (i) => 100 + ((i % width * 17 + i ~/ width * 23) % 100)));
void fill(Uint8List image, double l, double t, double r, double b, int value) {
  for (var y = (t * height).floor(); y < b * height; y++) {
    for (var x = (l * width).floor(); x < r * width; x++) { image[y * width + x] = value; }
  }
}
DocumentQualityReading read(Uint8List bytes, {bool card = false, bool portrait = true}) =>
    analyzeDocumentLuminance(bytes, width, height, card: card, hasPortrait: portrait);

void main() {
  test('clear regions work for passport and both card sides', () {
    expect(read(fixture()).issue, isNull);
    expect(read(fixture(), card: true).issue, isNull);
    expect(read(fixture(), card: true, portrait: false).issue, isNull);
  });
  test('sharp surrounding text does not mask an unclear portrait', () {
    final bytes = fixture();
    fill(bytes, .075, .27, .32, .82, 150);
    expect(read(bytes).issue, DocumentQualityIssue.portrait);
  });
  test('localized portrait and text reflections block a sharp page', () {
    final portrait = fixture(), text = fixture();
    fill(portrait, .10, .40, .23, .65, 255);
    fill(text, .50, .35, .69, .58, 255);
    expect(read(portrait).issue, DocumentQualityIssue.reflection);
    expect(read(text).issue, DocumentQualityIssue.reflection);
  });
  test('washed-out portrait and low light get specific guidance', () {
    final bytes = fixture();
    fill(bytes, .075, .27, .32, .82, 240);
    expect(read(bytes).issue, DocumentQualityIssue.reflection);
    expect(read(Uint8List(width * height)..fillRange(0, width * height, 20)).issue, DocumentQualityIssue.dark);
  });
  test('non-clipped bright veil in a detailed portrait is reflection guidance', () {
    final bytes = fixture();
    fill(bytes, .135, .41, .195, .545, 220);
    expect(read(bytes).issue, DocumentQualityIssue.reflection);
  });
  test('box-blurred portrait does not pass on sharp surrounding text', () {
    final bytes = fixture(), source = fixture();
    for (var y = 65; y < 215; y++) {
      for (var x = 22; x < 118; x++) {
        var sum = 0;
        for (var dy = -4; dy <= 4; dy++) {
          for (var dx = -4; dx <= 4; dx++) { sum += source[(y + dy) * width + x + dx]; }
        }
        bytes[y * width + x] = (sum / 81).round();
      }
    }
    expect(read(bytes).issue, DocumentQualityIssue.portrait);
  });
  test('exterior highlights and absent back-side portrait are harmless', () {
    final bytes = fixture();
    fill(bytes, 0, 0, 1, .12, 255);
    expect(read(bytes).issue, isNull);
    fill(bytes, .12, .42, .13, .43, 255);
    expect(read(bytes).issue, isNull);
    fill(bytes, .075, .10, .32, .27, 150);
    expect(read(bytes, card: true, portrait: false).issue, isNull);
  });
  test('hold resets for movement, glare, gaps and retries', () {
    final hold = DocumentQualityHold();
    const good = DocumentQualityReading(null, [100, 110, 120]);
    for (var now = 0; now < 900; now += 120) { expect(hold.update(good, now).ready, isFalse); }
    expect(hold.update(good, 960).ready, isTrue);
    expect(hold.update(const DocumentQualityReading(null, [150, 160, 170]), 1080).issue, DocumentQualityIssue.motion);
    hold.reset();
    expect(hold.update(good, 3000).ready, isFalse);
    expect(hold.update(good, 5000).ready, isFalse);
    expect(hold.update(const DocumentQualityReading(DocumentQualityIssue.reflection), 5120).ready, isFalse);
  });
  test('padded BGRA and all rotations produce equivalent displayed readings', () {
    // Use a complete guide to exercise raw-pixel access independently of UI.
    final gray = fixture();
    final expected = read(gray);
    for (var turns = 0; turns < 4; turns++) {
      final rw = turns.isOdd ? height : width, rh = turns.isOdd ? width : height;
      final stride = rw * 4 + 16;
      final bytes = Uint8List(stride * rh);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final (rx, ry) = switch (turns) {
            1 => (y, rh - 1 - x), 2 => (rw - 1 - x, rh - 1 - y),
            3 => (rw - 1 - y, x), _ => (x, y),
          };
          final i = ry * stride + rx * 4, v = gray[y * width + x];
          bytes[i] = v; bytes[i + 1] = v; bytes[i + 2] = v; bytes[i + 3] = 255;
        }
      }
      final reading = analyzeDocumentFrameQuality(bytes: bytes, width: rw, height: rh,
          rowStride: stride, pixelStride: 4, bgra: true, quarterTurns: turns, guide: [0, 0, 1, 1]);
      expect(reading.issue, expected.issue);
      expect(reading.signature, expected.signature);
    }
  });
  test('truncated planes and low resolution fail closed', () {
    expect(analyzeDocumentFrameQuality(bytes: Uint8List(2), width: 640, height: 480, rowStride: 640).issue,
        DocumentQualityIssue.unavailable);
    expect(analyzeDocumentFrameQuality(bytes: Uint8List(200 * 100), width: 200, height: 100, rowStride: 200).issue,
        DocumentQualityIssue.resolution);
  });
  test('RGBA analysis uses luminance rather than alpha as image detail', () {
    final source = fixture(), bytes = Uint8List(width * height * 4);
    for (var i = 0; i < source.length; i++) {
      bytes[i * 4] = source[i]; bytes[i * 4 + 1] = source[i];
      bytes[i * 4 + 2] = source[i]; bytes[i * 4 + 3] = 255;
    }
    final reading = analyzeDocumentFrameQuality(bytes: bytes, width: width,
      height: height, rowStride: width * 4, pixelStride: 4, rgba: true, guide: [0, 0, 1, 1]);
    expect(reading.issue, isNull);
    expect(reading.signature, read(source).signature);
  });
  test('iOS BGRA adapter with null bytesPerPixel reaches quality readiness', () {
    final source = fixture();
    const rowStride = width * 4 + 16;
    final bytes = Uint8List(rowStride * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * rowStride + x * 4, value = source[y * width + x];
        bytes[i] = value; bytes[i + 1] = value;
        bytes[i + 2] = value; bytes[i + 3] = 255;
      }
    }
    // Same nullable metadata forwarded by _documentQuality(CameraImage).
    const int? bytesPerPixel = null;
    final reading = analyzeDocumentFrameQuality(bytes: bytes, width: width,
      height: height, rowStride: rowStride, pixelStride: bytesPerPixel,
      bgra: true, guide: [0, 0, 1, 1]);
    expect(reading.issue, isNull);
    expect(reading.signature, read(source).signature);
    final hold = DocumentQualityHold();
    for (var now = 0; now <= 960; now += 120) {
      expect(hold.update(reading, now).ready, now >= 900);
    }
  });
}
