import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/src/jpeg_encoder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('BaselineJpegEncoder produces compact valid JFIF decoded by Flutter', () async {
    const w = 240;
    const h = 180;
    final rgb = Uint8List(w * h * 3);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 3;
        rgb[i] = (x * 255 ~/ w);
        rgb[i + 1] = (y * 255 ~/ h);
        rgb[i + 2] = ((x + y) * 127 ~/ (w + h));
      }
    }

    final jpeg = BaselineJpegEncoder.encodeRgb(rgb, width: w, height: h, quality: 75);
    expect(jpeg.length, greaterThan(500));
    expect(jpeg.length, lessThan(20000));
    // Valid SOI + EOI markers
    expect(jpeg[0], 0xff);
    expect(jpeg[1], 0xd8);
    expect(jpeg[jpeg.length - 2], 0xff);
    expect(jpeg[jpeg.length - 1], 0xd9);

    // Decode with Flutter's real native JPEG codec
    final codec = await ui.instantiateImageCodec(jpeg);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, w);
    expect(frame.image.height, h);
    frame.image.dispose();
  });
}
