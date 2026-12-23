/// Privacy policy only; never an input to the KYC approval decision.
enum CaptureProtectionMode { disabled, normal, restricted }

enum CaptureProtectionPlatform { android, ios, unsupported }

class CaptureProtectionStatus {
  final CaptureProtectionMode mode;
  final CaptureProtectionPlatform platform;
  /// Full platform controls are available (iOS protection is partial).
  final bool supported;
  /// Platform controls were applied; not a guarantee on compromised devices.
  final bool active;
  final String reason;
  const CaptureProtectionStatus({
    required this.mode,
    required this.platform,
    required this.supported,
    required this.active,
    required this.reason,
  });
}

class CaptureProtectionException implements Exception {
  final String code;
  final String message;
  const CaptureProtectionException(this.code, this.message);
  @override
  String toString() => message;
}

/// Await platform controls before starting a native verification session.
/// Injectable operations keep lifecycle and fail-closed behaviour testable.
class CaptureProtectionController {
  final CaptureProtectionMode mode;
  final CaptureProtectionPlatform platform;
  final Future<void> Function() enable;
  final Future<void> Function() disable;
  Future<CaptureProtectionStatus>? _activation;
  Future<void>? _cleanup;
  bool _attempted = false;
  bool _disposed = false;

  CaptureProtectionController({
    required this.mode,
    required this.platform,
    required this.enable,
    required this.disable,
  });

  Future<CaptureProtectionStatus> activate() {
    if (_disposed) throw StateError('Capture protection has been disposed.');
    return _activation ??= _activate();
  }

  Future<CaptureProtectionStatus> _activate() async {
    final supported = platform == CaptureProtectionPlatform.android;
    CaptureProtectionStatus status(bool active, String reason) =>
        CaptureProtectionStatus(
          mode: mode,
          platform: platform,
          supported: supported,
          active: active,
          reason: reason,
        );
    if (mode == CaptureProtectionMode.disabled) return status(false, 'disabled');
    if (mode == CaptureProtectionMode.restricted && !supported) {
      throw const CaptureProtectionException(
        'CAPTURE_PROTECTION_UNSUPPORTED',
        'Restricted capture protection requires a supported native Android app. '
            'This platform cannot enforce the requested screenshot and recording controls.',
      );
    }
    if (platform == CaptureProtectionPlatform.unsupported) {
      return status(false, 'platform_capture_protection_unavailable');
    }
    _attempted = true;
    try {
      await enable();
      return status(true, supported ? 'platform_controls_applied' : 'partial_platform_controls_applied');
    } catch (_) {
      // Undo any partially applied controls without replacing the original error.
      try { await disable(); } catch (_) {}
      _attempted = false;
      if (mode == CaptureProtectionMode.restricted) {
        throw const CaptureProtectionException(
          'CAPTURE_PROTECTION_FAILED',
          'Capture protection could not be applied. Verification was not started.',
        );
      }
      return status(false, 'platform_controls_failed');
    }
  }

  Future<void> dispose() {
    _disposed = true;
    return _cleanup ??= _dispose();
  }

  Future<void> _dispose() async {
    try { await _activation; } catch (_) {}
    if (_attempted) {
      _attempted = false;
      await disable();
    }
  }
}
