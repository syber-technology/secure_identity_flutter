import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';
import 'package:flutter/material.dart';

void main() {
  test('all document sides retain exact full-scene bytes rather than the guide crop', () async {
    final source = Uint8List.fromList(List.generate(200, (i) => i));
    for (final kind in [CaptureKind.passport, CaptureKind.nationalIdFront, CaptureKind.nationalIdBack]) {
      final prepared = await prepareCapturedImage(
        bytes: source, kind: kind, viewportSize: const Size(400, 800),
        frame: const Rect.fromLTWH(80, 200, 240, 160),
      );
      expect(identical(prepared.bytes, source), isTrue);
      expect(prepared.contentType, 'image/jpeg');
    }
  });

  test('camera views accompany only the document grant and exact source is uploaded', () async {
    final source = Uint8List.fromList(List.generate(200, (i) => i));
    final views = [source, Uint8List.fromList(source.reversed.toList()), Uint8List(200)];
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      if (request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['kind'], 'document');
        expect(body['documentFrames'], views.map(base64Encode).toList());
        return http.Response(jsonEncode({'data': {'grantId': 'doc-fixture', 'uploadUrl': '/upload-fixture', 'headers': {}}}), 200);
      }
      expect(request.bodyBytes, source);
      return http.Response('{}', 201);
    });
    final controller = SecureIdentityController(const SecureIdentityConfiguration(
      sessionToken: 'inert-unit-test-session', apiBaseUrl: 'https://example.test',
    ));
    controller.transport = SecureIdentityTransport(baseUrl: 'https://example.test', sessionToken: 'inert-unit-test-session', client: client);
    await controller.upload(CaptureAsset(kind: CaptureKind.passport, jpeg: source, documentFrames: views));
    expect(requests, 2);
    expect(controller.documentGrantId, 'doc-fixture');
    controller.dispose();
  });

  test('mismatched or incomplete camera views are rejected before any upload', () async {
    final source = Uint8List(200);
    final controller = SecureIdentityController(const SecureIdentityConfiguration(
      sessionToken: 'inert-unit-test-session', apiBaseUrl: 'https://example.test',
    ));
    for (final views in [
      [source, source],
      [Uint8List.fromList(List.filled(200, 1)), source, source],
    ]) {
      await expectLater(controller.upload(CaptureAsset(kind: CaptureKind.passport, jpeg: source, documentFrames: views)), throwsA(isA<SecureIdentityException>()));
    }
    controller.dispose();
  });
}
