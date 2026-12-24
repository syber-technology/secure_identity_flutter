import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/src/liveness_frames.dart';
import 'package:secure_identity_flutter/src/models.dart';

void main() {
  // A 64x32 BGRA frame whose red channel marks the top-left corner.
  LivenessPlane marked() {
    final bytes = Uint8List(64 * 32 * 4);
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        bytes[(y * 64 + x) * 4 + 2] = 255;
      }
    }
    return (bytes: bytes, bytesPerRow: 64 * 4, bytesPerPixel: 4);
  }

  String corner(int rotation, {bool mirrored = false}) {
    final image = uprightLivenessRgb(
        planes: [marked()],
        width: 64,
        height: 32,
        android: false,
        rotationDegrees: rotation,
        mirrored: mirrored)!;
    bool red(int x, int y) => image.rgb[(y * image.width + x) * 3] == 255;
    final right = image.width - 1, bottom = image.height - 1;
    return '${image.width}x${image.height} ${[
      if (red(0, 0)) 'top-left',
      if (red(right, 0)) 'top-right',
      if (red(0, bottom)) 'bottom-left',
      if (red(right, bottom)) 'bottom-right',
    ].join()}';
  }

  test('frames are turned clockwise upright and unmirrored', () {
    expect(corner(0), '64x32 top-left');
    expect(corner(90), '32x64 top-right');
    expect(corner(180), '64x32 bottom-right');
    expect(corner(270), '32x64 bottom-left');
    expect(corner(0, mirrored: true), '64x32 top-right');
  });

  test('Android single-plane NV21 frames are converted', () {
    final bytes = Uint8List(64 * 32 * 3 ~/ 2)..fillRange(0, 64 * 32 * 3 ~/ 2, 128);
    final image = uprightLivenessRgb(
        planes: [(bytes: bytes, bytesPerRow: 64, bytesPerPixel: 1)],
        width: 64,
        height: 32,
        android: true,
        rotationDegrees: 270);
    expect(image!.width, 32);
    expect(image.rgb.every((v) => v == 128), isTrue);
  });

  test('the buffer keeps the first, key and latest frames within its limit', () {
    final buffer = LivenessFrameBuffer<int>(capacity: 5);
    for (var i = 0; i < 20; i++) {
      buffer.add(i, key: i == 3);
    }
    expect(buffer.frames, [0, 3, 17, 18, 19]);
  });

  test('a challenge ending on a head turn still needs the face to return', () {
    var tracker = const LivenessTracker(steps: ['blink', 'left', 'right']);
    void feed(double yaw, double eyes, [int times = 3]) {
      for (var i = 0; i < times; i++) {
        tracker = tracker.advanceFrame(yaw: yaw, eyesOpen: eyes);
      }
    }

    feed(0, .6);
    feed(0, .4, 1); // Half-closed eyes are not a blink.
    expect(tracker.messageKey, 'blink');
    feed(20, .1, 1); // Neither is closing them with the head turned.
    expect(tracker.messageKey, 'blink');
    feed(0, .1, 1);
    feed(0, .55, 2);
    feed(20, .6);
    feed(-20, .6);
    expect(tracker.complete, isFalse);
    expect(tracker.messageKey, 'center');
    feed(0, .6, 2);
    expect(tracker.complete, isTrue);
  });
}
