import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'device_info.dart';
import 'models.dart';

const secureIdentitySdkVersion = '1.3.1';

Uri resolveUploadUri(String baseUrl, String uploadUrl) {
  final uploadUri = Uri.parse(uploadUrl);
  if (uploadUri.hasScheme) return uploadUri;
  final baseUri = Uri.parse(baseUrl);
  return baseUri.resolveUri(uploadUri);
}

/// API transport. The temporary session token is sent only as a bearer token;
/// no API secret or long-lived credential is accepted by this package.
class SecureIdentityTransport {
  final String baseUrl;
  final String sessionToken;
  final http.Client client;
  int _eventSequence = 0;
  String? _device;
  bool _deviceRead = false;
  SecureIdentityTransport(
      {required this.baseUrl, required this.sessionToken, http.Client? client})
      : client = client ?? http.Client();
  Map<String, String> get _auth => {
        'Authorization': 'Bearer $sessionToken',
        'Accept': 'application/json',
        'X-Veyra-SDK-Version': secureIdentitySdkVersion,
        if (_device != null) 'X-Veyra-Device': _device!,
      };
  Uri _uri(String path) => Uri.parse(
      '${baseUrl.replaceFirst(RegExp(r'/$'), '')}/v1/mobile/sessions/$path');
  Future<Map<String, dynamic>> _json(http.Response response) async {
    Map<String, dynamic> body = {};
    if (response.body.isNotEmpty)
      body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = body['error'];
      throw SecureIdentityException(
        error is Map
            ? '${error['message'] ?? 'Request failed.'} (${error['code'] ?? response.statusCode})'
            : 'Request failed (${response.statusCode}).',
        recoverable: response.statusCode >= 500,
        code: error is Map ? error['code'] as String? : null,
      );
    }
    return body;
  }

  Future<SecureIdentitySession> configuration() async {
    if (!_deviceRead) {
      _device = await readDeviceHeader();
      _deviceRead = true;
    }
    return SecureIdentitySession.fromJson(
        await _json(await client.get(_uri('configuration'), headers: _auth)));
  }

  /// Records the applicant's explicit consent in the existing session audit.
  /// The trusted integrator still supplies consent when creating the session.
  Future<void> recordConsent(String policyVersion) async {
    if (policyVersion.trim().isEmpty || policyVersion.length > 64) {
      throw const SecureIdentityException(
          'A valid consent policy is required.');
    }
    // A resumed session may already have events from an earlier SDK instance.
    // Conflicts never imply consent: advance and persist a new audit event.
    for (var attempt = 0; attempt < 16; attempt++) {
      final response = await client.post(
        _uri('events'),
        headers: {..._auth, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'event': 'consent_accepted',
          'sequence': _eventSequence++,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'metadata': {'policyVersion': policyVersion},
        }),
      );
      if (response.statusCode == 409) continue;
      await _json(response);
      return;
    }
    throw const SecureIdentityException(
        'Consent could not be recorded. Please request a fresh session.');
  }

  Future<LivenessChallenge?> requestLivenessChallenge() async {
    final response = await client.post(
      _uri('liveness/challenge'),
      headers: {..._auth, 'Content-Type': 'application/json'},
      body: jsonEncode({}),
    );
    if (response.statusCode == 503 || response.statusCode == 404) {
      return null;
    }
    final body = await _json(response);
    final data = body['data'] as Map<String, dynamic>?;
    if (data == null) return null;
    return LivenessChallenge.fromJson(data);
  }

  Future<UploadGrant> requestUpload(
    CaptureKind kind,
    int bytes, {
    String contentType = 'image/jpeg',
    List<Uint8List> documentFrames = const [],
    String? livenessChallengeToken,
    List<Uint8List> livenessFrames = const [],
  }) async {
    final response = await client.post(
      _uri('uploads'),
      headers: {..._auth, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'kind': captureKindUploadWireValue(kind),
        'contentType': contentType,
        'maxSizeBytes': bytes,
        if (documentFrames.isNotEmpty)
          'documentFrames': documentFrames.map(base64Encode).toList(),
        if (kind == CaptureKind.selfie &&
            livenessChallengeToken != null &&
            livenessFrames.length >= 12)
          'livenessCapture': {
            'challengeToken': livenessChallengeToken,
            'frames': livenessFrames.map(base64Encode).toList(),
          },
      }),
    );
    final body = await _json(response);
    return UploadGrant.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<void> putUpload(
    UploadGrant grant,
    Uint8List jpeg, {
    String contentType = 'image/jpeg',
  }) async {
    final relativeUpload = !Uri.parse(grant.uploadUrl).hasScheme;
    final response = await client.put(
      resolveUploadUri(baseUrl, grant.uploadUrl),
      headers: {
        'Content-Type': contentType,
        if (relativeUpload) 'Authorization': 'Bearer $sessionToken',
        ...grant.headers,
      },
      body: jpeg,
    );
    if (response.statusCode < 200 || response.statusCode >= 300)
      throw const SecureIdentityException('Image upload failed.');
  }

  Future<void> submit(
      {required String documentGrantId,
      String? backDocumentGrantId,
      String? selfieGrantId}) async {
    await _json(await client.post(_uri('submit'),
        headers: {..._auth, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'documentGrantId': documentGrantId,
          if (backDocumentGrantId != null)
            'backDocumentGrantId': backDocumentGrantId,
          if (selfieGrantId != null) 'selfieGrantId': selfieGrantId
        })));
  }

  Future<SecureIdentitySession> status() async =>
      SecureIdentitySession.fromJson(
          await _json(await client.get(_uri('status'), headers: _auth)));
  Future<void> cancel() async {
    await _json(await client.post(_uri('cancel'), headers: _auth));
  }
}
