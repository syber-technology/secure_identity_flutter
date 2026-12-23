import 'package:flutter/services.dart';
import 'capture_protection.dart';

/// Built-in native capture protection handled directly by SecureIdentityFlutterPlugin
/// (Android FLAG_SECURE + DisplayManager recording check; iOS UIScreen.isCaptured +
/// secure layer + app-switcher blur shield). No third-party plugin dependency required.
class NativeCaptureProtection {
  static const _channel =
      MethodChannel('com.veyra.secure_identity_flutter/capture_protection');

  static Future<void> _requireAcknowledgement(String method) async {
    if (await _channel.invokeMethod<bool>(method) != true) {
      throw PlatformException(code: 'CAPTURE_PROTECTION_FAILED');
    }
  }

  static Future<void> enable(CaptureProtectionPlatform platform) async {
    if (platform == CaptureProtectionPlatform.android ||
        platform == CaptureProtectionPlatform.ios) {
      await _requireAcknowledgement('enable');
    }
  }

  static Future<void> disable(CaptureProtectionPlatform platform) async {
    if (platform == CaptureProtectionPlatform.android ||
        platform == CaptureProtectionPlatform.ios) {
      await _requireAcknowledgement('disable');
    }
  }

  static Future<bool> isRecording() async {
    return (await _channel.invokeMethod<bool>('isRecording')) == true;
  }
}
