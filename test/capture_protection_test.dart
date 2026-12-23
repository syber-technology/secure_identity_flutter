import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

void main() {
  const config = SecureIdentityConfiguration(
    sessionToken: 'temporary-session-token',
    apiBaseUrl: 'https://verify.example/api',
  );
  test('normal is the default; legacy opt-out remains compatible', () {
    expect(config.effectiveCaptureProtection, CaptureProtectionMode.normal);
    const disabled = SecureIdentityConfiguration(
      sessionToken: 'temporary-session-token', apiBaseUrl: 'https://verify.example/api',
      screenshotProtectionEnabled: false,
    );
    expect(disabled.effectiveCaptureProtection, CaptureProtectionMode.disabled);
    const explicit = SecureIdentityConfiguration(
      sessionToken: 'temporary-session-token', apiBaseUrl: 'https://verify.example/api',
      screenshotProtectionEnabled: false, captureProtection: CaptureProtectionMode.restricted,
    );
    expect(explicit.effectiveCaptureProtection, CaptureProtectionMode.restricted);
  });

  for (final platform in CaptureProtectionPlatform.values) {
    for (final mode in CaptureProtectionMode.values) {
      test('$platform / $mode follows policy and cleans up applied controls', () async {
        var enabled = 0;
        var disabled = 0;
        final protection = CaptureProtectionController(
          mode: mode, platform: platform,
          enable: () async { enabled++; },
          disable: () async { disabled++; },
        );
        if (mode == CaptureProtectionMode.restricted &&
            platform != CaptureProtectionPlatform.android) {
          await expectLater(protection.activate(), throwsA(isA<CaptureProtectionException>()));
          expect(enabled, 0);
        } else {
          final status = await protection.activate();
          expect(status.supported, platform == CaptureProtectionPlatform.android);
          expect(status.active, mode != CaptureProtectionMode.disabled &&
              platform != CaptureProtectionPlatform.unsupported);
          expect(identical(await protection.activate(), status), isTrue);
        }
        await protection.dispose();
        await protection.dispose();
        expect(disabled, enabled);
      });
    }
  }
  for (final mode in [CaptureProtectionMode.normal, CaptureProtectionMode.restricted]) {
    test('$mode handles native activation failure without an unhandled exception', () async {
      var cleanup = 0;
      final protection = CaptureProtectionController(
        mode: mode, platform: CaptureProtectionPlatform.android,
        enable: () async => throw StateError('Native protection unavailable'),
        disable: () async { cleanup++; },
      );
      if (mode == CaptureProtectionMode.restricted) {
        await expectLater(protection.activate(), throwsA(isA<CaptureProtectionException>()));
      } else {
        final status = await protection.activate();
        expect(status.active, isFalse);
        expect(status.reason, 'platform_controls_failed');
      }
      await protection.dispose();
      expect(cleanup, 1);
    });
  }
  test('disposal during activation waits and restores platform state once', () async {
    final nativeReady = Completer<void>();
    var cleanup = 0;
    final protection = CaptureProtectionController(
      mode: CaptureProtectionMode.normal, platform: CaptureProtectionPlatform.android,
      enable: () => nativeReady.future,
      disable: () async { cleanup++; },
    );
    final ready = protection.activate();
    final closed = protection.dispose();
    expect(cleanup, 0);
    nativeReady.complete();
    await ready;
    await closed;
    expect(cleanup, 1);
    expect(() => protection.activate(), throwsStateError);
  });
}
