import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

void main() {
  test('manual capture is not blocked by document analysis', () {
    expect(
      manualCaptureButtonEnabled(
        busy: false,
        autoCapturing: false,
        capturingPhoto: false,
        cameraReady: true,
      ),
      isTrue,
    );

    expect(
      manualCaptureButtonEnabled(
        busy: false,
        autoCapturing: false,
        capturingPhoto: true,
        cameraReady: true,
      ),
      isFalse,
    );
  });

  test('spatial luminance sharpness respects row and pixel stride', () {
    final bytes = Uint8List(20 * 64);
    for (var y = 0; y < 20; y++) {
      for (var x = 0; x < 24; x++) {
        bytes[y * 64 + x * 2] = (x * 7 + y * 3) % 255;
      }
    }

    final sharpness = spatialLuminanceSharpness(
      bytes: bytes,
      width: 24,
      height: 20,
      rowStride: 64,
      pixelStride: 2,
    );

    expect(sharpness, greaterThan(0));
  });

  test('empty or flat luminance data does not report sharpness', () {
    expect(
      spatialLuminanceSharpness(
        bytes: Uint8List(20 * 64),
        width: 24,
        height: 20,
        rowStride: 64,
        pixelStride: 2,
      ),
      0,
    );
  });

  test('selfie exposure rejects backlight and accepts even lighting', () {
    SelfieExposureAnalysis analyze(int faceValue, int backgroundValue) {
      const width = 60;
      const height = 60;
      final bytes = Uint8List(width * height);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final inFace = x >= 18 && x <= 42 && y >= 12 && y <= 48;
          bytes[y * width + x] = inFace ? faceValue : backgroundValue;
        }
      }
      return analyzeSelfieExposure(
        bytes: bytes,
        width: width,
        height: height,
        rowStride: width,
        faceLeft: .3,
        faceTop: .2,
        faceRight: .7,
        faceBottom: .8,
      );
    }

    expect(analyze(80, 230).strongBacklight, isTrue);
    expect(analyze(150, 150).strongBacklight, isFalse);
    expect(analyze(250, 120).strongBacklight, isTrue);
    expect(
      const SelfieExposureAnalysis(
        faceBrightness: 155,
        backgroundBrightness: 165,
        faceHighlightRatio: .22,
        faceShadowRatio: .08,
      ).strongBacklight,
      isFalse,
    );
  });

  test('three-plane YUV camera frames convert to NV21 with stride', () {
    final converted = yuv420ToNv21(
      width: 4,
      height: 2,
      planes: [
        (
          bytes: Uint8List.fromList([1, 2, 3, 4, 99, 99, 5, 6, 7, 8]),
          bytesPerRow: 6,
          bytesPerPixel: 1,
        ),
        (
          bytes: Uint8List.fromList([10, 0, 11]),
          bytesPerRow: 3,
          bytesPerPixel: 2,
        ),
        (
          bytes: Uint8List.fromList([20, 0, 21]),
          bytesPerRow: 3,
          bytesPerPixel: 2,
        ),
      ],
    );

    expect(converted,
        Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 20, 10, 21, 11]));
  });

  test('invalid YUV plane data cannot produce a partial camera frame', () {
    expect(
      yuv420ToNv21(
        width: 4,
        height: 2,
        planes: [
          (bytes: Uint8List(1), bytesPerRow: 4, bytesPerPixel: 1),
          (bytes: Uint8List(1), bytesPerRow: 2, bytesPerPixel: 1),
          (bytes: Uint8List(1), bytesPerRow: 2, bytesPerPixel: 1),
        ],
      ),
      isNull,
    );
  });

  test(
      'LivenessTracker advances steps when conditions are met and stable frames are sufficient',
      () {
    var tracker = const LivenessTracker();

    // Step 0: Align face
    expect(tracker.step, 0);

    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 1.0);
    expect(tracker.stableFrames, 1);
    expect(tracker.step, 0);

    tracker = tracker.advanceFrame(yaw: 2, eyesOpen: 1.0);
    expect(tracker.stableFrames, 2);

    // Step 0 requires 3 frames
    tracker = tracker.advanceFrame(yaw: -3, eyesOpen: 1.0);
    expect(tracker.step, 1);
    expect(tracker.stableFrames, 0);

    // Step 1: Turn left as seen in the mirrored front-camera preview.
    tracker = tracker.advanceFrame(yaw: 20, eyesOpen: 1.0);
    tracker = tracker.advanceFrame(yaw: 22, eyesOpen: 1.0);
    tracker = tracker.advanceFrame(yaw: 18, eyesOpen: 1.0);
    expect(tracker.step, 2);

    // Step 2: Turn right as seen in the mirrored front-camera preview.
    tracker = tracker.advanceFrame(yaw: -20, eyesOpen: 1.0);
    tracker = tracker.advanceFrame(yaw: -16, eyesOpen: 1.0);
    tracker = tracker.advanceFrame(yaw: -18, eyesOpen: 1.0);
    expect(tracker.step, 3);

    // Step 3: Blink (eyesOpen < 0.3) - requires 1 frame
    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.1);
    expect(tracker.step, 4);

    // Step 4: Open eyes (eyesOpen > 0.7) - requires 2 frames
    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.9);
    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.9);

    // Finally, look straight at the camera again.
    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.9);
    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.9);

    expect(tracker.complete, isTrue);
    expect(tracker.progress, 1.0);
  });

  test('liveness cannot skip blink when eye probabilities are unavailable', () {
    var tracker = const LivenessTracker(step: 3);
    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: null);
    expect(tracker.step, 3);
    expect(tracker.stableFrames, 0);
  });

  test('passport frame is landscape and uses 86% width in portrait viewports',
      () {
    const viewport = Size(400, 800);
    final frame = passportFrameForSize(viewport);
    expect(frame.width, closeTo(viewport.width * .86, .01));
    expect(frame.width / frame.height, closeTo(1.42, .01));
    expect(frame.left, closeTo(viewport.width * .07, .01));
    expect(frame.right, closeTo(viewport.width * .93, .01));
    expect(frame.top, greaterThanOrEqualTo(0));
    expect(frame.bottom, lessThanOrEqualTo(viewport.height));

    final cardFrame = documentFrameForSize(viewport, CaptureKind.nationalIdFront);
    expect(cardFrame.width, closeTo(viewport.width * .86, .01));
    expect(cardFrame.width / cardFrame.height, closeTo(1.586, .01));
  });

  test('landscape document frame sizing remains unchanged', () {
    const landscape = Size(800, 400);
    final frame = passportFrameForSize(landscape);
    expect(frame.width, closeTo(400 * 1.24, .01));
    expect(frame.width / frame.height, closeTo(1.42, .01));

    const wide = Size(1000, 800);
    final wideFrame = passportFrameForSize(wide);
    expect(wideFrame.width, closeTo(wide.width * .90, .01));
  });

  test('selfie guide crop keeps its geometry and declares PNG bytes',
      () async {
    const viewport = Size(400, 800);
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 400, 800),
      Paint()..color = const Color(0xff111111),
    );
    final guide = passportFrameForSize(viewport);
    canvas.drawRect(guide, Paint()..color = const Color(0xffeeeeee));
    final sourceImage = await recorder.endRecording().toImage(400, 800);
    final sourceData =
        await sourceImage.toByteData(format: ImageByteFormat.png);
    sourceImage.dispose();

    final prepared = await prepareCapturedImage(
      bytes: sourceData!.buffer.asUint8List(),
      kind: CaptureKind.selfie,
      viewportSize: viewport,
      frame: guide,
    );
    expect(prepared.contentType, 'image/png');
    final codec = await instantiateImageCodec(prepared.bytes);
    final output = (await codec.getNextFrame()).image;

    expect(output.width / output.height, closeTo(1.42, .02));
    expect(output.height, lessThan(800));
    output.dispose();
    codec.dispose();
  });
}
