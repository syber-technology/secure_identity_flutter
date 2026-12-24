import 'dart:convert';
import 'package:flutter/services.dart';

/// Device description shown to reviewers on the case. Self-reported and purely
/// informational; a failure to read it never blocks verification.
Future<String?> readDeviceHeader() async {
  try {
    const channel =
        MethodChannel('com.veyra.secure_identity_flutter/capture_protection');
    final info = await channel
        .invokeMapMethod<String, Object?>('deviceInfo')
        .timeout(const Duration(seconds: 2));
    if (info == null || info.isEmpty) return null;
    return base64Encode(utf8.encode(jsonEncode(info)));
  } catch (_) {
    return null;
  }
}
