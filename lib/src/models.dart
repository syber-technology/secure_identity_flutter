import 'dart:math' as math;
import 'dart:typed_data';
import 'passport_capture_engine.dart';
import 'capture_protection.dart';

enum SecureIdentityLocale { en, ar }

enum VerificationStatus {
  created,
  inProgress,
  submitted,
  processing,
  completed,
  pendingReview,
  rejected,
  failed,
  canceled,
  expired
}

enum CaptureKind { passport, selfie, nationalIdFront, nationalIdBack }

extension CaptureKindDocument on CaptureKind {
  /// True for every identity-document surface (passport page or ID card side).
  bool get isDocument => this != CaptureKind.selfie;

  /// True for either side of the two-sided national ID card.
  bool get isNationalIdSide =>
      this == CaptureKind.nationalIdFront || this == CaptureKind.nationalIdBack;

  /// Framing ratio: passport data page ≈ 1.42, ID-1 card ≈ 1.586.
  double get documentAspectRatio => isNationalIdSide ? 1.586 : 1.42;
}

/// Document type owned by the signed server session configuration.
enum SecureIdentityDocumentType { sudanesePassport, sudaneseNationalId }

SecureIdentityDocumentType documentTypeFromWire(Object? value) =>
    value == 'sudanese_national_id'
        ? SecureIdentityDocumentType.sudaneseNationalId
        : SecureIdentityDocumentType.sudanesePassport;

/// Ordered document captures required by [type]; the selfie always follows.
List<CaptureKind> documentCaptureSequence(SecureIdentityDocumentType type) =>
    type == SecureIdentityDocumentType.sudaneseNationalId
        ? const [CaptureKind.nationalIdFront, CaptureKind.nationalIdBack]
        : const [CaptureKind.passport];

/// Wire value for the mobile upload grant `kind`.
String captureKindUploadWireValue(CaptureKind kind) => switch (kind) {
      CaptureKind.passport => 'document',
      CaptureKind.nationalIdFront => 'document',
      CaptureKind.nationalIdBack => 'document_back',
      CaptureKind.selfie => 'selfie',
    };

enum SecureIdentityThemeMode { light, dark }

class SecureIdentityAppearance {
  final ColorValue primaryColor;
  /// Secondary branded accents. Omit to derive them from the primary color.
  final ColorValue? secondaryColor;
  final ColorValue backgroundColor;
  final ColorValue textColor;
  final double borderRadius;
  final String? logoAsset;
  /// Optional client name shown in the Option C header pill and footer.
  final String? companyName;
  /// Optional font family applied across all SDK screens (e.g. 'DIN Next LT Arabic').
  final String? fontFamily;
  final SecureIdentityThemeMode themeMode;
  const SecureIdentityAppearance({
    this.primaryColor = const ColorValue(0xff20c45c),
    this.secondaryColor,
    this.backgroundColor = const ColorValue(0xffffffff),
    this.textColor = const ColorValue(0xff141210),
    this.borderRadius = 16,
    this.logoAsset,
    this.companyName,
    this.fontFamily,
    this.themeMode = SecureIdentityThemeMode.light,
  });
}

/// A dependency-free color representation, useful in configuration and tests.
class ColorValue {
  final int value;
  const ColorValue(this.value);
}

class SecureIdentityConfiguration {
  final String sessionToken;
  final String apiBaseUrl;
  final SecureIdentityLocale locale;
  final SecureIdentityAppearance appearance;
  final Duration pollInterval;
  final bool allowCancel;
  final bool screenshotProtectionEnabled;

  /// Omit for normal mode. Explicit mode takes precedence over the legacy bool.
  final CaptureProtectionMode? captureProtection;
  final void Function(CaptureProtectionStatus status)? onCaptureProtection;
  CaptureProtectionMode get effectiveCaptureProtection =>
      captureProtection ??
      (screenshotProtectionEnabled
          ? CaptureProtectionMode.normal
          : CaptureProtectionMode.disabled);

  /// When true, skip the guided liveness challenge and capture an ordinary selfie.
  final bool disableLiveness;
  final List<CaptureKind> captureKinds;
  final bool showResultSummary;
  final bool showHelpScreens;
  final PassportCaptureEngine passportCaptureEngine;

  /// Optional client-supplied consent wording shown on the consent screen.
  /// When omitted, a plain consent request is shown.
  final String? consentText;

  /// Optional handler that opens the client's full terms/privacy policy.
  /// The "Read full terms" action is shown only when this is supplied.
  final void Function()? onOpenTerms;
  const SecureIdentityConfiguration({
    required this.sessionToken,
    required this.apiBaseUrl,
    this.locale = SecureIdentityLocale.en,
    this.appearance = const SecureIdentityAppearance(),
    this.pollInterval = const Duration(seconds: 3),
    this.allowCancel = true,
    this.screenshotProtectionEnabled = true,
    this.captureProtection,
    this.onCaptureProtection,
    this.disableLiveness = false,
    this.showResultSummary = false,
    this.showHelpScreens = false,
    this.passportCaptureEngine = PassportCaptureEngine.v1,
    this.consentText,
    this.onOpenTerms,
    this.captureKinds = const [CaptureKind.passport, CaptureKind.selfie],
  });

  void validate() {
    if (sessionToken.trim().length < 20) {
      throw const SecureIdentityException(
          'A temporary session token is required.');
    }
    final uri = Uri.tryParse(apiBaseUrl);
    final localDevelopmentHost = uri != null &&
        {
          'localhost',
          '127.0.0.1',
          '::1',
          '10.0.2.2',
        }.contains(uri.host);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' && localDevelopmentHost))) {
      throw const SecureIdentityException(
          'apiBaseUrl must use HTTPS except for a local development host.');
    }
    if (pollInterval < const Duration(seconds: 1) ||
        pollInterval > const Duration(seconds: 30)) {
      throw const SecureIdentityException(
          'pollInterval must be between one and 30 seconds.');
    }
    final kinds = captureKinds.toSet();
    final passportSet = {CaptureKind.passport, CaptureKind.selfie};
    final nationalIdSet = {
      CaptureKind.nationalIdFront,
      CaptureKind.nationalIdBack,
      CaptureKind.selfie,
    };
    if (kinds.length != captureKinds.length ||
        !(kinds.length == passportSet.length &&
                kinds.containsAll(passportSet) ||
            kinds.length == nationalIdSet.length &&
                kinds.containsAll(nationalIdSet))) {
      throw const SecureIdentityException(
          'captureKinds must be passport+selfie or nationalIdFront+nationalIdBack+selfie.');
    }
  }
}

class SecureIdentitySession {
  final String sessionId;
  final VerificationStatus status;
  final String? caseId;
  final String? resultEnvelope;
  final String? failureReason;
  final String? processingStage;
  final Object? result;
  final int? minimumAge;
  final bool allowExpiredDocument;

  /// From the signed server session (`configuration.flow.documentType`).
  final SecureIdentityDocumentType documentType;
  const SecureIdentitySession(
      {required this.sessionId,
      required this.status,
      this.caseId,
      this.resultEnvelope,
      this.failureReason,
      this.processingStage,
      this.result,
      this.minimumAge,
      this.allowExpiredDocument = false,
      this.documentType = SecureIdentityDocumentType.sudanesePassport});
  factory SecureIdentitySession.fromJson(Map<String, dynamic> json) {
    final configuration = json['configuration'];
    final flow = configuration is Map ? configuration['flow'] : null;
    return SecureIdentitySession(
      sessionId: json['sessionId'] as String? ?? '',
      status: verificationStatus(json['status'] as String?),
      caseId: json['caseId'] as String?,
      resultEnvelope: json['resultEnvelope'] as String?,
      failureReason:
          json['failureReason'] as String? ?? json['failureCode'] as String?,
      processingStage: json['processingStage'] as String?,
      result: json['result'],
      minimumAge: flow is Map && flow['minimumAge'] is num
          ? (flow['minimumAge'] as num).round()
          : null,
      allowExpiredDocument: flow is Map && flow['allowExpiredDocument'] == true,
      documentType:
          documentTypeFromWire(flow is Map ? flow['documentType'] : null),
    );
  }
}

class UploadGrant {
  final String uploadId;
  final String uploadUrl;
  final Map<String, String> headers;
  const UploadGrant(
      {required this.uploadId,
      required this.uploadUrl,
      this.headers = const {}});
  factory UploadGrant.fromJson(Map<String, dynamic> json) => UploadGrant(
        uploadId: json['grantId'] as String? ??
            json['uploadId'] as String? ??
            json['id'] as String? ??
            '',
        uploadUrl: json['uploadUrl'] as String? ??
            json['putUrl'] as String? ??
            json['url'] as String? ??
            '',
        headers: Map<String, String>.from(json['headers'] as Map? ?? const {}),
      );
}

class LivenessChallenge {
  final String challengeId;
  final String challengeToken;
  final List<String> steps;
  final DateTime? expiresAt;
  const LivenessChallenge({
    required this.challengeId,
    required this.challengeToken,
    required this.steps,
    this.expiresAt,
  });

  factory LivenessChallenge.fromJson(Map<String, dynamic> json) =>
      LivenessChallenge(
        challengeId: json['challengeId'] as String? ?? '',
        challengeToken: json['challengeToken'] as String? ?? '',
        steps: List<String>.from(json['steps'] as List? ?? const ['left', 'right', 'blink']),
        expiresAt: json['expiresAt'] is String
            ? DateTime.tryParse(json['expiresAt'] as String)
            : null,
      );
}

class CaptureAsset {
  final CaptureKind kind;
  final Uint8List jpeg;
  final String contentType;

  /// First view must be byte-for-byte identical to [jpeg].
  final List<Uint8List> documentFrames;

  /// Server-issued liveness challenge token & sampled frames for selfie uploads.
  final String? livenessChallengeToken;
  final List<Uint8List> livenessFrames;
  const CaptureAsset({
    required this.kind,
    required this.jpeg,
    this.contentType = 'image/jpeg',
    this.documentFrames = const [],
    this.livenessChallengeToken,
    this.livenessFrames = const [],
  });
}

class SecureIdentityResult {
  final String sessionId;
  final String? caseId;
  final VerificationStatus status;
  final String? resultEnvelope;
  final Object? result;
  const SecureIdentityResult({
    required this.sessionId,
    required this.status,
    this.caseId,
    this.resultEnvelope,
    this.result,
  });

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'status': verificationStatusWireValue(status),
        if (caseId != null) 'caseId': caseId,
        if (resultEnvelope != null) 'resultEnvelope': resultEnvelope,
        if (result != null) 'result': result,
      };
}

class SecureIdentityException implements Exception {
  final String message;
  final bool recoverable;
  final String? code;
  const SecureIdentityException(this.message,
      {this.recoverable = true, this.code});
  @override
  String toString() => 'SecureIdentityException: $message';
}

VerificationStatus verificationStatus(String? value) => switch (value) {
      'in_progress' => VerificationStatus.inProgress,
      'submitted' => VerificationStatus.submitted,
      'processing' => VerificationStatus.processing,
      'finalizing' => VerificationStatus.processing,
      'completed' => VerificationStatus.completed,
      'pending_review' => VerificationStatus.pendingReview,
      'rejected' => VerificationStatus.rejected,
      'failed' => VerificationStatus.failed,
      'canceled' => VerificationStatus.canceled,
      'expired' => VerificationStatus.expired,
      _ => VerificationStatus.created,
    };

String verificationStatusWireValue(VerificationStatus status) =>
    switch (status) {
      VerificationStatus.inProgress => 'in_progress',
      VerificationStatus.pendingReview => 'pending_review',
      _ => status.name,
    };

class LivenessTracker {
  final int step;
  final int stableFrames;
  final bool complete;
  final List<String> steps;

  /// How open the eyes looked while facing the camera. Blink thresholds are
  /// relative to it, because eye openness differs between people and phones.
  final double openEyes;

  const LivenessTracker({
    this.step = 0,
    this.stableFrames = 0,
    this.complete = false,
    this.steps = const ['left', 'right', 'blink'],
    this.openEyes = 0,
  });

  List<String> get _sequence {
    final seq = <String>['align'];
    for (final s in steps) {
      if (s == 'blink') {
        seq.add('blink');
        seq.add('open');
      } else if (s == 'left' || s == 'right') {
        seq.add(s);
      }
    }
    // The server requires the face to return to the camera after the last step.
    return seq.length >= 2
        ? [...seq, 'center']
        : const ['align', 'left', 'right', 'blink', 'open', 'center'];
  }

  double get progress {
    final seq = _sequence;
    if (complete) return 1.0;
    final key = step < seq.length ? seq[step] : 'center';
    return (step + (stableFrames / _targetFramesForKey(key)).clamp(0.0, 1.0)) /
        seq.length;
  }

  static int _targetFramesForKey(String key) =>
      key == 'blink' ? 1 : (key == 'open' || key == 'center' ? 2 : 3);

  LivenessTracker advanceFrame({
    required double yaw,
    required double? eyesOpen,
  }) {
    if (complete) return this;
    final seq = _sequence;
    if (step >= seq.length) {
      return LivenessTracker(
          step: step,
          stableFrames: 0,
          complete: true,
          steps: steps,
          openEyes: openEyes);
    }
    final key = seq[step];

    bool conditionMet = false;
    int nextStep = step;
    bool isComplete = false;

    var baseline = openEyes;
    if (key == 'align' && yaw.abs() < 8 && eyesOpen != null) {
      if (eyesOpen > baseline) baseline = eyesOpen;
    }
    // Eyes must be clearly closed, so the server can see the same blink.
    final closedBelow =
        baseline > 0 ? math.min(0.25, baseline * 0.5) : 0.25;
    final openAbove =
        baseline > 0.4 ? math.min(0.7, baseline * 0.85) : 0.7;

    if ((key == 'align' || key == 'center') && yaw.abs() < 8) {
      conditionMet = true;
    } else if (key == 'left' && yaw > 15) {
      conditionMet = true;
    } else if (key == 'right' && yaw < -15) {
      conditionMet = true;
    } else if (key == 'blink' &&
        yaw.abs() < 8 &&
        eyesOpen != null &&
        eyesOpen < closedBelow) {
      conditionMet = true;
    } else if (key == 'open' && eyesOpen != null && eyesOpen > openAbove) {
      conditionMet = true;
    }

    int newStable = conditionMet ? stableFrames + 1 : 0;

    if (conditionMet && newStable >= _targetFramesForKey(key)) {
      if (step == seq.length - 1) {
        isComplete = true;
      } else {
        nextStep = step + 1;
      }
      newStable = 0;
    }

    return LivenessTracker(
      step: nextStep,
      stableFrames: newStable,
      complete: isComplete,
      steps: steps,
      openEyes: baseline,
    );
  }

  String get messageKey {
    if (complete) return 'complete';
    final seq = _sequence;
    return step < seq.length ? seq[step] : '';
  }
}
