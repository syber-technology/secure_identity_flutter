import 'package:flutter/services.dart';

/// Camera frame payload passed to the platform vision channel
/// (Apple Vision on iOS 13+, Google ML Kit on Android API 21+).
class VisionFrameInput {
  const VisionFrameInput({
    required this.bytes,
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.format,
    required this.rotationDegrees,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final int bytesPerRow;

  /// `"nv21"` on Android, `"bgra8888"` on iOS.
  final String format;

  /// Upright rotation in degrees (`0`, `90`, `180`, `270`).
  final int rotationDegrees;

  Map<String, Object?> toMap() => {
        'bytes': bytes,
        'width': width,
        'height': height,
        'bytesPerRow': bytesPerRow,
        'format': format,
        'rotationDegrees': rotationDegrees,
      };
}

class DetectedFace {
  const DetectedFace({
    required this.boundingBox,
    this.headEulerAngleY,
    this.leftEyeOpenProbability,
    this.rightEyeOpenProbability,
  });

  final Rect boundingBox;
  final double? headEulerAngleY;
  final double? leftEyeOpenProbability;
  final double? rightEyeOpenProbability;

  static DetectedFace fromMap(Map<Object?, Object?> raw) {
    final left = (raw['left'] as num?)?.toDouble() ?? 0.0;
    final top = (raw['top'] as num?)?.toDouble() ?? 0.0;
    final right = (raw['right'] as num?)?.toDouble() ?? 0.0;
    final bottom = (raw['bottom'] as num?)?.toDouble() ?? 0.0;
    return DetectedFace(
      boundingBox: Rect.fromLTRB(left, top, right, bottom),
      headEulerAngleY: (raw['headEulerAngleY'] as num?)?.toDouble(),
      leftEyeOpenProbability:
          (raw['leftEyeOpenProbability'] as num?)?.toDouble(),
      rightEyeOpenProbability:
          (raw['rightEyeOpenProbability'] as num?)?.toDouble(),
    );
  }
}

class RecognizedTextBlock {
  const RecognizedTextBlock({
    required this.text,
    required this.boundingBox,
  });

  final String text;
  final Rect boundingBox;

  static RecognizedTextBlock fromMap(Map<Object?, Object?> raw) {
    final left = (raw['left'] as num?)?.toDouble() ?? 0.0;
    final top = (raw['top'] as num?)?.toDouble() ?? 0.0;
    final right = (raw['right'] as num?)?.toDouble() ?? 0.0;
    final bottom = (raw['bottom'] as num?)?.toDouble() ?? 0.0;
    return RecognizedTextBlock(
      text: (raw['text'] as String?) ?? '',
      boundingBox: Rect.fromLTRB(left, top, right, bottom),
    );
  }
}

class RecognizedTextResult {
  const RecognizedTextResult({
    required this.text,
    required this.blocks,
  });

  final String text;
  final List<RecognizedTextBlock> blocks;

  static RecognizedTextResult fromMap(Map<Object?, Object?> raw) {
    final rawBlocks = raw['blocks'];
    final blocks = <RecognizedTextBlock>[];
    if (rawBlocks is List) {
      for (final item in rawBlocks) {
        if (item is Map<Object?, Object?>) {
          blocks.add(RecognizedTextBlock.fromMap(item));
        }
      }
    }
    return RecognizedTextResult(
      text: (raw['text'] as String?) ?? '',
      blocks: blocks,
    );
  }
}

class NativeVisionChannel {
  static const MethodChannel channel =
      MethodChannel('com.veyra.secure_identity_flutter/vision');
}

class NativeFaceDetector {
  NativeFaceDetector({MethodChannel? channel})
      : _channel = channel ?? NativeVisionChannel.channel;

  final MethodChannel _channel;
  bool _closed = false;

  Future<List<DetectedFace>> processImage(VisionFrameInput input) async {
    if (_closed) return const [];
    final response = await _channel.invokeMethod<Object?>(
      'detectFaces',
      input.toMap(),
    );
    if (response is! List) return const [];
    final faces = <DetectedFace>[];
    for (final item in response) {
      if (item is Map<Object?, Object?>) {
        faces.add(DetectedFace.fromMap(item));
      }
    }
    return faces;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _channel.invokeMethod<void>('closeFaceDetector');
    } on MissingPluginException {
      // Safe no-op in unit tests / unsupported platforms.
    }
  }
}

class NativeTextRecognizer {
  NativeTextRecognizer({MethodChannel? channel})
      : _channel = channel ?? NativeVisionChannel.channel;

  final MethodChannel _channel;
  bool _closed = false;

  Future<RecognizedTextResult> processImage(VisionFrameInput input) async {
    if (_closed) {
      return const RecognizedTextResult(text: '', blocks: []);
    }
    final response = await _channel.invokeMethod<Object?>(
      'recognizeText',
      input.toMap(),
    );
    if (response is Map<Object?, Object?>) {
      return RecognizedTextResult.fromMap(response);
    }
    return const RecognizedTextResult(text: '', blocks: []);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _channel.invokeMethod<void>('closeTextRecognizer');
    } on MissingPluginException {
      // Safe no-op in unit tests / unsupported platforms.
    }
  }
}
