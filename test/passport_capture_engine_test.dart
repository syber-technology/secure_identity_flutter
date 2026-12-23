import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

void main() {
  test('v1 analysis detects a framed page boundary and rejects glare', () {
    const width = 200;
    const height = 100;
    final bytes = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final inside = x >= 16 && x <= 184 && y >= 30 && y <= 70;
        bytes[y * width + x] = inside ? 120 + ((x + y) % 30) : 20;
      }
    }
    final clear = analyzePassportFrame(
      bytes: bytes,
      width: width,
      height: height,
      rowStride: width,
    );
    expect(clear.edgeCoverage, greaterThan(.10));
    expect(clear.passesFraming, isTrue);
    expect(clear.glare, lessThan(.18));

    for (var y = 42; y < 58; y++) {
      for (var x = 92; x < 108; x++) {
        bytes[y * width + x] = 255;
      }
    }
    final glare = analyzePassportFrame(
      bytes: bytes,
      width: width,
      height: height,
      rowStride: width,
    );
    expect(glare.glare, greaterThan(clear.glare));
  });

  test('invalid planes fail closed', () {
    final result = analyzePassportFrame(
      bytes: Uint8List(2),
      width: 2,
      height: 2,
      rowStride: 2,
    );
    expect(result.passesQuality, isFalse);
    expect(result.passesFraming, isFalse);
  });

  test('quarter-turn analysis matches the same displayed frame', () {
    const displayWidth = 200;
    const displayHeight = 100;
    final display = Uint8List(displayWidth * displayHeight);
    for (var y = 0; y < displayHeight; y++) {
      for (var x = 0; x < displayWidth; x++) {
        final inside = x >= 16 && x <= 184 && y >= 30 && y <= 70;
        display[y * displayWidth + x] = inside ? 120 + ((x + y) % 30) : 20;
      }
    }
    final rotated = Uint8List(displayWidth * displayHeight);
    // Clockwise raw frame: raw(x, y) = display(x, W - 1 - y).
    for (var y = 0; y < displayWidth; y++) {
      for (var x = 0; x < displayHeight; x++) {
        rotated[y * displayHeight + x] =
            display[x * displayWidth + (displayWidth - 1 - y)];
      }
    }
    final expected = analyzePassportFrame(
      bytes: display,
      width: displayWidth,
      height: displayHeight,
      rowStride: displayWidth,
    );
    final actual = analyzePassportFrame(
      bytes: rotated,
      width: displayHeight,
      height: displayWidth,
      rowStride: displayHeight,
      quarterTurns: 1,
    );
    expect(actual.glare, closeTo(expected.glare, .0001));
    expect(actual.sharpness, closeTo(expected.sharpness, .0001));
    expect(actual.edgeCoverage, closeTo(expected.edgeCoverage, .0001));
    expect(actual.centerContrast, closeTo(expected.centerContrast, .0001));
  });
}
