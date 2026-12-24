import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/src/transport.dart';

void main() {
  test('the reported SDK version matches the package version', () {
    final version = RegExp(r'^version:\s*(\S+)', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync())!
        .group(1);
    expect(secureIdentitySdkVersion, version);
  });
}
