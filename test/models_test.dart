import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

void main() {
  test('rejected API status is terminal', () {
    expect(verificationStatus('rejected'), VerificationStatus.rejected);
  });

  test('configuration rejects short tokens', () {
    expect(
        () => const SecureIdentityConfiguration(
                sessionToken: 'short', apiBaseUrl: 'https://example.test')
            .validate(),
        throwsA(isA<SecureIdentityException>()));
  });
  test('liveness challenge is enabled by default and can be disabled', () {
    const config = SecureIdentityConfiguration(
        sessionToken: '12345678901234567890',
        apiBaseUrl: 'https://example.test');
    expect(config.disableLiveness, isFalse);
    expect(config.showResultSummary, isFalse);
    expect(config.showHelpScreens, isFalse);
    expect(
        const SecureIdentityConfiguration(
                sessionToken: '12345678901234567890',
                apiBaseUrl: 'https://example.test',
                disableLiveness: true,
                showResultSummary: true)
            .showResultSummary,
        isTrue);
  });
  test('appearance defaults to Option C light design and keeps explicit dark', () {
    expect(const SecureIdentityAppearance().themeMode,
        SecureIdentityThemeMode.light);
    expect(
      const SecureIdentityAppearance(themeMode: SecureIdentityThemeMode.dark)
          .themeMode,
      SecureIdentityThemeMode.dark,
    );
  });
  test('status values map from API wire format', () {
    expect(
        verificationStatus('pending_review'), VerificationStatus.pendingReview);
    expect(verificationStatus('completed'), VerificationStatus.completed);
    expect(verificationStatus('unknown'), VerificationStatus.created);
    expect(verificationStatus('processing'), VerificationStatus.processing);
    expect(verificationStatusWireValue(VerificationStatus.pendingReview),
        'pending_review');
  });
  test('result serializes Flutter enum names to API wire values', () {
    const result = SecureIdentityResult(
      sessionId: 'session-id',
      status: VerificationStatus.pendingReview,
      caseId: 'case-id',
    );
    expect(result.toJson(), {
      'sessionId': 'session-id',
      'status': 'pending_review',
      'caseId': 'case-id',
    });
  });
  test('relative database upload URLs use the configured API host', () {
    expect(
      resolveUploadUri(
        'https://verify.example/api',
        '/api/v1/mobile/sessions/uploads/grant-id/content',
      ).toString(),
      'https://verify.example/api/v1/mobile/sessions/uploads/grant-id/content',
    );
  });
  test('absolute S3 upload URLs remain unchanged', () {
    const uploadUrl =
        'https://evidence.s3.eu-west-1.amazonaws.com/path/file?signature=value';
    expect(
      resolveUploadUri('https://verify.example/api', uploadUrl).toString(),
      uploadUrl,
    );
  });
  test('database uploads include mobile authorization', () async {
    final client = MockClient((request) async {
      expect(
        request.url.toString(),
        'https://verify.example/api/v1/mobile/sessions/uploads/grant/content',
      );
      expect(request.headers['authorization'], 'Bearer temporary-token');
      return http.Response('', 201);
    });
    final transport = SecureIdentityTransport(
      baseUrl: 'https://verify.example/api',
      sessionToken: 'temporary-token',
      client: client,
    );
    await transport.putUpload(
      const UploadGrant(
        uploadId: 'grant',
        uploadUrl: '/api/v1/mobile/sessions/uploads/grant/content',
      ),
      Uint8List.fromList([1, 2, 3]),
    );
  });
  test('presigned uploads never receive mobile authorization', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'evidence.example');
      expect(request.headers.containsKey('authorization'), isFalse);
      return http.Response('', 200);
    });
    final transport = SecureIdentityTransport(
      baseUrl: 'https://verify.example/api',
      sessionToken: 'temporary-token',
      client: client,
    );
    await transport.putUpload(
      const UploadGrant(
        uploadId: 'grant',
        uploadUrl: 'https://evidence.example/file?signature=value',
      ),
      Uint8List.fromList([1, 2, 3]),
    );
  });
  test('LivenessTracker follows randomized server-issued step order', () {
    var tracker = const LivenessTracker(steps: ['blink', 'right', 'left']);
    expect(tracker.messageKey, 'align');
    for (var i = 0; i < 3; i++) {
      tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.9);
    }
    expect(tracker.messageKey, 'blink');
    tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.1);
    expect(tracker.messageKey, 'open');
    for (var i = 0; i < 2; i++) {
      tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.9);
    }
    expect(tracker.messageKey, 'right');
    for (var i = 0; i < 3; i++) {
      tracker = tracker.advanceFrame(yaw: -20, eyesOpen: 0.9);
    }
    expect(tracker.messageKey, 'left');
    for (var i = 0; i < 3; i++) {
      tracker = tracker.advanceFrame(yaw: 20, eyesOpen: 0.9);
    }
    expect(tracker.messageKey, 'center');
    for (var i = 0; i < 2; i++) {
      tracker = tracker.advanceFrame(yaw: 0, eyesOpen: 0.9);
    }
    expect(tracker.complete, isTrue);
  });
  test('requestLivenessChallenge and selfie livenessCapture wire format', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/liveness/challenge')) {
        return http.Response(
          '{"data":{"challengeId":"ch_1","challengeToken":"tok.sig","steps":["right","blink","left"]}}',
          201,
        );
      }
      return http.Response(
        '{"data":{"grantId":"g_1","uploadUrl":"/api/v1/mobile/sessions/uploads/g_1/content"}}',
        200,
      );
    });
    final transport = SecureIdentityTransport(
      baseUrl: 'https://verify.example/api',
      sessionToken: 'temporary-token-1234567890',
      client: client,
    );
    final challenge = await transport.requestLivenessChallenge();
    expect(challenge, isNotNull);
    expect(challenge!.steps, ['right', 'blink', 'left']);

    final frames = List.generate(12, (i) => Uint8List.fromList([i, 1, 2, 3]));
    await transport.requestUpload(
      CaptureKind.selfie,
      4,
      livenessChallengeToken: challenge.challengeToken,
      livenessFrames: frames,
    );
    expect(requests.length, 2);
    expect(requests[1].body.contains('"livenessCapture"'), isTrue);
    expect(requests[1].body.contains('"challengeToken":"tok.sig"'), isTrue);
  });
}
