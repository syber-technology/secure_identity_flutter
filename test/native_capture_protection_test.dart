import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/src/capture_protection.dart';
import 'package:secure_identity_flutter/src/native_capture_protection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel =
      MethodChannel('com.veyra.secure_identity_flutter/capture_protection');

  for (final acknowledgement in [true, false, null]) {
    test('Android requires native acknowledgement: $acknowledgement', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => acknowledgement);
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      final operation =
          NativeCaptureProtection.enable(CaptureProtectionPlatform.android);
      if (acknowledgement == true) {
        await operation;
      } else {
        await expectLater(operation, throwsA(isA<PlatformException>()));
      }
    });
  }

  test('isRecording delegates to built-in native capture_protection channel',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isRecording') return true;
      return false;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    expect(await NativeCaptureProtection.isRecording(), isTrue);
  });
}
