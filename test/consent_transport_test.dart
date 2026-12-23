import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

void main() {
  test('consent is recorded with a bearer token and no identity data', () async {
    var requests = 0;
    final transport = SecureIdentityTransport(
      baseUrl: 'https://verify.example/api',
      sessionToken: 'temporary-test-token',
      client: MockClient((request) async {
        requests++;
        expect(request.url.path, '/api/v1/mobile/sessions/events');
        expect(request.headers['authorization'], 'Bearer temporary-test-token');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['event'], 'consent_accepted');
        expect(body['metadata'], {'policyVersion': 'v1'});
        expect(body['sequence'], 0);
        expect(DateTime.tryParse(body['timestamp'] as String), isNotNull);
        return http.Response('{"ok":true}', 201);
      }),
    );
    await transport.recordConsent('v1');
    expect(requests, 1);
    transport.client.close();
  });

  test('a sequence conflict is retried, never treated as recorded consent',
      () async {
    final sequences = <int>[];
    final transport = SecureIdentityTransport(
      baseUrl: 'https://verify.example/api',
      sessionToken: 'temporary-test-token',
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sequences.add(body['sequence'] as int);
        return sequences.length == 1
            ? http.Response('{"error":{"code":"event_conflict"}}', 409)
            : http.Response('{"ok":true}', 201);
      }),
    );
    await transport.recordConsent('v1');
    expect(sequences, [0, 1]);
    transport.client.close();
  });

  test('a consent write error is propagated to the applicant flow', () async {
    final transport = SecureIdentityTransport(
      baseUrl: 'https://verify.example/api',
      sessionToken: 'temporary-test-token',
      client: MockClient((request) async =>
          http.Response('{"error":{"code":"unavailable"}}', 503)),
    );
    await expectLater(transport.recordConsent('v1'),
        throwsA(isA<SecureIdentityException>()));
    transport.client.close();
  });

  test('primary and secondary branding can be configured independently', () {
    const colors = SecureIdentityAppearance(
      primaryColor: ColorValue(0xff2563eb),
      secondaryColor: ColorValue(0xffa855f7),
    );
    expect(colors.primaryColor.value, 0xff2563eb);
    expect(colors.secondaryColor!.value, 0xffa855f7);
    expect(const SecureIdentityAppearance().secondaryColor, isNull);
  });
}
