import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

void main() {
  test('submit is idempotent', () async {
    int submitCount = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/submit')) {
        submitCount++;
        // Delay to simulate network and test concurrent calls
        await Future.delayed(const Duration(milliseconds: 50));
        return http.Response('{}', 200);
      }
      return http.Response('{}', 200);
    });

    final config = const SecureIdentityConfiguration(
      sessionToken: '12345678901234567890',
      apiBaseUrl: 'https://example.test',
    );
    final controller = SecureIdentityController(config);
    // Replace transport client with mock
    controller.transport = SecureIdentityTransport(
      baseUrl: config.apiBaseUrl,
      sessionToken: config.sessionToken,
      client: client,
    );

    // Mock upload IDs to bypass validation
    controller.documentGrantId = 'doc-123';
    controller.selfieGrantId = 'selfie-123';

    // Call submit concurrently
    await Future.wait([
      controller.submit(),
      controller.submit(),
      controller.submit(),
    ]);

    expect(submitCount, 1);
  });
}
