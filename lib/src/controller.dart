import 'dart:async';
import 'models.dart';
import 'transport.dart';

class SecureIdentityController {
  final SecureIdentityConfiguration configuration;
  late SecureIdentityTransport transport;
  final _changes = StreamController<VerificationStatus>.broadcast();
  Timer? _poller;
  bool _refreshing = false;
  SecureIdentitySession? _session;

  /// Passport page or national ID front.
  String? documentGrantId;

  /// National ID back only; never set for passports.
  String? backDocumentGrantId;
  String? selfieGrantId;
  SecureIdentityController(this.configuration) {
    configuration.validate();
    transport = SecureIdentityTransport(
        baseUrl: configuration.apiBaseUrl,
        sessionToken: configuration.sessionToken);
  }
  Stream<VerificationStatus> get states => _changes.stream;
  SecureIdentitySession? get session => _session;

  /// Pinned from the signed session configuration at [start]; status polls
  /// never change the required capture sequence.
  SecureIdentityDocumentType documentType =
      SecureIdentityDocumentType.sudanesePassport;
  List<CaptureKind> get documentSequence =>
      documentCaptureSequence(documentType);
  SecureIdentityResult? get result {
    final current = _session;
    if (current == null ||
        !{
          VerificationStatus.completed,
          VerificationStatus.pendingReview,
          VerificationStatus.rejected,
          VerificationStatus.failed,
          VerificationStatus.canceled,
          VerificationStatus.expired,
        }.contains(current.status)) return null;
    return SecureIdentityResult(
      sessionId: current.sessionId,
      status: current.status,
      caseId: current.caseId,
      resultEnvelope: current.resultEnvelope,
      result: current.result,
    );
  }

  Future<void> start() async {
    _session = await transport.configuration();
    documentType = _session!.documentType;
    _changes.add(_session!.status);
  }

  Future<void> consent({String policyVersion = 'v1'}) =>
      transport.recordConsent(policyVersion);

  Future<LivenessChallenge?> requestLivenessChallenge() =>
      transport.requestLivenessChallenge();

  Future<void> upload(CaptureAsset asset) async {
    final frames = asset.documentFrames;
    if (frames.isNotEmpty &&
        (!asset.kind.isDocument ||
            frames.length != 3 ||
            frames.any((frame) => frame.length > 2 * 1024 * 1024) ||
            frames.first.length != asset.jpeg.length ||
            frames.first
                .asMap()
                .entries
                .any((entry) => entry.value != asset.jpeg[entry.key]))) {
      throw const SecureIdentityException(
          'Document camera views must match the selected document image.');
    }
    final grant = await transport.requestUpload(
      asset.kind,
      asset.jpeg.length,
      contentType: asset.contentType,
      documentFrames: asset.documentFrames,
      livenessChallengeToken: asset.livenessChallengeToken,
      livenessFrames: asset.livenessFrames,
    );
    await transport.putUpload(
      grant,
      asset.jpeg,
      contentType: asset.contentType,
    );
    switch (asset.kind) {
      case CaptureKind.passport:
      case CaptureKind.nationalIdFront:
        documentGrantId = grant.uploadId;
      case CaptureKind.nationalIdBack:
        backDocumentGrantId = grant.uploadId;
      case CaptureKind.selfie:
        selfieGrantId = grant.uploadId;
    }
  }

  bool _submitting = false;

  Future<void> submit() async {
    if (_submitting) return;
    if (documentGrantId == null)
      throw const SecureIdentityException(
          'A document image is required before submission.');
    final nationalId =
        documentType == SecureIdentityDocumentType.sudaneseNationalId;
    if (nationalId && backDocumentGrantId == null)
      throw const SecureIdentityException(
          'The back of the national ID is required before submission.');
    if (selfieGrantId == null)
      throw const SecureIdentityException(
          'A selfie image is required before submission.');
    _submitting = true;
    try {
      await transport.submit(
          documentGrantId: documentGrantId!,
          backDocumentGrantId: nationalId ? backDocumentGrantId : null,
          selfieGrantId: selfieGrantId);
      _beginPolling();
    } catch (e) {
      _submitting = false;
      rethrow;
    }
  }

  void _beginPolling() {
    _poller?.cancel();
    _poller = Timer.periodic(configuration.pollInterval, (_) => refresh());
    refresh();
  }

  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      _session = await transport.status();
      if (_changes.isClosed) return;
      _changes.add(_session!.status);
      if ({
        VerificationStatus.completed,
        VerificationStatus.pendingReview,
        VerificationStatus.rejected,
        VerificationStatus.failed,
        VerificationStatus.canceled,
        VerificationStatus.expired
      }.contains(_session!.status)) {
        _poller?.cancel();
      }
    } on SecureIdentityException catch (error) {
      if (error.code == 'mobile_session_invalid') {
        final current = _session;
        _session = SecureIdentitySession(
          sessionId: current?.sessionId ?? '',
          status: VerificationStatus.expired,
          caseId: current?.caseId,
          processingStage: current?.processingStage,
        );
        _poller?.cancel();
        _changes.add(VerificationStatus.expired);
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> cancel() async {
    _poller?.cancel();
    await transport.cancel();
    final current = _session;
    _session = SecureIdentitySession(
      sessionId: current?.sessionId ?? '',
      status: VerificationStatus.canceled,
      caseId: current?.caseId,
      resultEnvelope: current?.resultEnvelope,
      failureReason: current?.failureReason,
      processingStage: current?.processingStage,
      result: current?.result,
    );
    _changes.add(VerificationStatus.canceled);
  }

  void dispose() {
    _poller?.cancel();
    _changes.close();
    transport.client.close();
  }
}
