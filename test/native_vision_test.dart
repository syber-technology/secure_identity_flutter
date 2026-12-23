import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/src/native_vision.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = NativeVisionChannel.channel;

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('NativeFaceDetector parses faces, yaw, and eye probabilities', () async {
    String? capturedMethod;
    Map<Object?, Object?>? capturedArgs;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      capturedMethod = call.method;
      capturedArgs = call.arguments as Map<Object?, Object?>?;
      if (call.method == 'detectFaces') {
        return [
          {
            'left': 100.0,
            'top': 120.0,
            'right': 340.0,
            'bottom': 380.0,
            'headEulerAngleY': -18.5,
            'leftEyeOpenProbability': 0.92,
            'rightEyeOpenProbability': 0.88,
          }
        ];
      }
      return null;
    });

    final detector = NativeFaceDetector();
    final faces = await detector.processImage(VisionFrameInput(
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      width: 640,
      height: 480,
      bytesPerRow: 2560,
      format: 'bgra8888',
      rotationDegrees: 90,
    ));

    expect(capturedMethod, 'detectFaces');
    expect(capturedArgs?['format'], 'bgra8888');
    expect(capturedArgs?['rotationDegrees'], 90);
    expect(faces, hasLength(1));
    expect(faces.single.boundingBox.left, 100.0);
    expect(faces.single.boundingBox.width, 240.0);
    expect(faces.single.headEulerAngleY, -18.5);
    expect(faces.single.leftEyeOpenProbability, 0.92);
    expect(faces.single.rightEyeOpenProbability, 0.88);

    await detector.close();
    expect(await detector.processImage(VisionFrameInput(
      bytes: Uint8List(4),
      width: 640,
      height: 480,
      bytesPerRow: 2560,
      format: 'bgra8888',
      rotationDegrees: 0,
    )), isEmpty);
  });

  test('NativeTextRecognizer parses full text and bounding blocks', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'recognizeText') {
        return {
          'text': 'P<SDNAHMED<<MOHAMED\nP012345670SDN9205141M3008206',
          'blocks': [
            {
              'text': 'P<SDNAHMED<<MOHAMED',
              'left': 40.0,
              'top': 260.0,
              'right': 600.0,
              'bottom': 310.0,
            }
          ],
        };
      }
      return null;
    });

    final recognizer = NativeTextRecognizer();
    final res = await recognizer.processImage(VisionFrameInput(
      bytes: Uint8List(16),
      width: 640,
      height: 480,
      bytesPerRow: 640,
      format: 'nv21',
      rotationDegrees: 0,
    ));

    expect(res.text, contains('P<SDN'));
    expect(res.blocks, hasLength(1));
    expect(res.blocks.single.boundingBox.left, 40.0);
    expect(res.blocks.single.boundingBox.width, 560.0);
    await recognizer.close();
  });
}
