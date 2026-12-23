import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

const _token = '12345678901234567890';

SecureIdentityController _controller(
  MockClient client, {
  List<CaptureKind> kinds = const [CaptureKind.passport, CaptureKind.selfie],
}) {
  final config = SecureIdentityConfiguration(
    sessionToken: _token,
    apiBaseUrl: 'https://example.test',
    captureKinds: kinds,
  );
  final controller = SecureIdentityController(config);
  controller.transport = SecureIdentityTransport(
    baseUrl: config.apiBaseUrl,
    sessionToken: config.sessionToken,
    client: client,
  );
  return controller;
}

Map<String, dynamic> _session(String documentType) => {
      'sessionId': 's1',
      'status': 'created',
      'configuration': {
        'flow': {'documentType': documentType},
      },
    };

void main() {
  group('configuration', () {
    test('accepts passport+selfie and nationalIdFront+back+selfie', () {
      const SecureIdentityConfiguration(
              sessionToken: _token, apiBaseUrl: 'https://example.test')
          .validate();
      const SecureIdentityConfiguration(
        sessionToken: _token,
        apiBaseUrl: 'https://example.test',
        captureKinds: [
          CaptureKind.nationalIdFront,
          CaptureKind.nationalIdBack,
          CaptureKind.selfie,
        ],
      ).validate();
    });

    test('rejects partial or mixed capture kinds', () {
      for (final kinds in [
        [CaptureKind.nationalIdFront, CaptureKind.selfie],
        [CaptureKind.passport, CaptureKind.nationalIdBack, CaptureKind.selfie],
        [CaptureKind.passport],
      ]) {
        expect(
          () => SecureIdentityConfiguration(
            sessionToken: _token,
            apiBaseUrl: 'https://example.test',
            captureKinds: kinds,
          ).validate(),
          throwsA(isA<SecureIdentityException>()),
        );
      }
    });
  });

  test('upload kind wire mapping', () {
    expect(captureKindUploadWireValue(CaptureKind.passport), 'document');
    expect(captureKindUploadWireValue(CaptureKind.nationalIdFront), 'document');
    expect(captureKindUploadWireValue(CaptureKind.nationalIdBack),
        'document_back');
    expect(captureKindUploadWireValue(CaptureKind.selfie), 'selfie');
  });

  test('capture sequence comes from signed session documentType', () {
    expect(
      SecureIdentitySession.fromJson(_session('sudanese_national_id'))
          .documentType,
      SecureIdentityDocumentType.sudaneseNationalId,
    );
    expect(SecureIdentitySession.fromJson({'sessionId': 'x'}).documentType,
        SecureIdentityDocumentType.sudanesePassport);
    expect(
        documentCaptureSequence(SecureIdentityDocumentType.sudaneseNationalId),
        [CaptureKind.nationalIdFront, CaptureKind.nationalIdBack]);
    expect(documentCaptureSequence(SecureIdentityDocumentType.sudanesePassport),
        [CaptureKind.passport]);
  });

  test('ID frames use the 1.586 card ratio; passport keeps 1.42', () {
    const size = Size(400, 800);
    final card = documentFrameForSize(size, CaptureKind.nationalIdBack);
    final passport = documentFrameForSize(size, CaptureKind.passport);
    expect(card.width / card.height, closeTo(1.586, .001));
    expect(passport.width / passport.height, closeTo(1.42, .001));
    expect(passportFrameForSize(size), passport);
  });

  test('ID back requires TD1 (3x30) MRZ, not passport TD3', () {
    const td1 = 'IDSDN1234567<8<<<<<<<<<<<<<<<\n'
        '9001017M3001017SDN<<<<<<<<<<<2\n'
        'SAMPLE<<HOLDER<<<<<<<<<<<<<<<<';
    const td3 = 'P<SDNSAMPLE<<HOLDER<<<<<<<<<<<<<<<<<<<<<<<<<\n'
        'P012345678SDN9001017M3001017<<<<<<<<<<<<<<04';
    expect(hasNationalIdTd1Mrz(td1), isTrue);
    expect(hasNationalIdTd1Mrz(td3), isFalse);
    expect(hasPassportTd3Mrz(td3), isTrue);
    expect(hasPassportTd3Mrz(td1), isFalse);
  });

  test('ID sides upload explicitly and submit front/back/selfie grants',
      () async {
    final kinds = <String>[];
    Map<String, dynamic>? submitBody;
    var grant = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/configuration')) {
        return http.Response(jsonEncode(_session('sudanese_national_id')), 200);
      }
      if (path.endsWith('/uploads')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        kinds.add(body['kind'] as String);
        expect((body['documentFrames'] as List?)?.length,
            body['kind'] == 'selfie' ? isNull : 3);
        grant++;
        return http.Response(
            jsonEncode({
              'data': {'grantId': 'g$grant', 'uploadUrl': '/put/$grant'}
            }),
            200);
      }
      if (path.endsWith('/submit')) {
        submitBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{}', 200);
      }
      return http.Response(
          jsonEncode({'sessionId': 's1', 'status': 'processing'}), 200);
    });
    final controller = _controller(client, kinds: const [
      CaptureKind.nationalIdFront,
      CaptureKind.nationalIdBack,
      CaptureKind.selfie,
    ]);
    await controller.start();
    expect(controller.documentSequence,
        [CaptureKind.nationalIdFront, CaptureKind.nationalIdBack]);

    Uint8List bytes(int seed) =>
        Uint8List.fromList(List.generate(200, (i) => (i + seed) % 256));
    final front = bytes(1);
    final back = bytes(2);
    await controller.upload(CaptureAsset(
        kind: CaptureKind.nationalIdFront,
        jpeg: front,
        documentFrames: [front, bytes(3), bytes(4)]));

    // Back without its own 3 frames whose first view equals the image is rejected.
    await expectLater(
        controller.upload(CaptureAsset(
            kind: CaptureKind.nationalIdBack,
            jpeg: back,
            documentFrames: [front, bytes(5), bytes(6)])),
        throwsA(isA<SecureIdentityException>()));

    await controller.upload(CaptureAsset(
        kind: CaptureKind.nationalIdBack,
        jpeg: back,
        documentFrames: [back, bytes(5), bytes(6)]));
    expect(controller.selfieGrantId, isNull,
        reason: 'ID back must never populate the selfie grant');

    // Submission waits for the selfie.
    await expectLater(
        controller.submit(), throwsA(isA<SecureIdentityException>()));

    await controller
        .upload(CaptureAsset(kind: CaptureKind.selfie, jpeg: bytes(9)));
    await controller.submit();
    controller.dispose();

    expect(kinds, ['document', 'document_back', 'selfie']);
    expect(submitBody, {
      'documentGrantId': 'g1',
      'backDocumentGrantId': 'g2',
      'selfieGrantId': 'g3',
    });
  });

  test('national ID submit requires the back side', () async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/configuration')) {
        return http.Response(jsonEncode(_session('sudanese_national_id')), 200);
      }
      return http.Response('{}', 200);
    });
    final controller = _controller(client);
    await controller.start();
    controller.documentGrantId = 'front';
    controller.selfieGrantId = 'selfie';
    await expectLater(
        controller.submit(), throwsA(isA<SecureIdentityException>()));
    controller.dispose();
  });

  test('passport submit omits backDocumentGrantId', () async {
    Map<String, dynamic>? submitBody;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/configuration')) {
        return http.Response(jsonEncode(_session('sudanese_passport')), 200);
      }
      if (request.url.path.endsWith('/submit')) {
        submitBody = jsonDecode(request.body) as Map<String, dynamic>;
      }
      return http.Response(
          jsonEncode({'sessionId': 's1', 'status': 'processing'}), 200);
    });
    final controller = _controller(client);
    await controller.start();
    controller.documentGrantId = 'doc';
    controller.backDocumentGrantId = 'stray';
    controller.selfieGrantId = 'selfie';
    await controller.submit();
    controller.dispose();
    expect(submitBody, {'documentGrantId': 'doc', 'selfieGrantId': 'selfie'});
  });
}
