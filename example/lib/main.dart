import 'package:flutter/material.dart';
import 'package:secure_identity_flutter/secure_identity_flutter.dart';

const sessionToken = String.fromEnvironment('SESSION_TOKEN');
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Secure Identity example',
        theme: ThemeData(
            colorSchemeSeed: const Color(0xff13a6a0), useMaterial3: true),
        home: Builder(
            builder: (context) => Scaffold(
                  appBar: AppBar(title: const Text('Secure Identity')),
                  body: Center(
                      child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SecureIdentityDesignPreview(),
                          ),
                        ),
                        child: const Text('Preview SDK screens'),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () async {
                          if (sessionToken.isEmpty || apiBaseUrl.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                'Run with --dart-define=SESSION_TOKEN=... and --dart-define=API_BASE_URL=...',
                              )),
                            );
                            return;
                          }
                          final result = await SecureIdentity.start(
                            context: context,
                            sessionToken: sessionToken,
                            apiBaseUrl: apiBaseUrl,
                            // Liveness is enabled by default; set true to explicitly skip it.
                            disableLiveness: false,
                          );
                          if (context.mounted && result != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(
                                      'Result: ${verificationStatusWireValue(result.status)}')),
                            );
                          }
                        },
                        child: const Text('Start verification'),
                      ),
                    ],
                  )),
                )),
      );
}
