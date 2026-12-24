import 'dart:typed_data';

/// One camera plane, independent of the camera plugin so it can be tested.
typedef LivenessPlane = ({Uint8List bytes, int bytesPerRow, int bytesPerPixel});

/// Converts a camera frame to an upright, unmirrored, downscaled RGB image,
/// which is what the server's liveness check expects. [rotationDegrees] is the
/// clockwise turn that makes the frame upright; [mirrored] is true when the
/// camera delivers a mirrored stream (the iOS front camera).
({Uint8List rgb, int width, int height})? uprightLivenessRgb({
  required List<LivenessPlane> planes,
  required int width,
  required int height,
  required bool android,
  required int rotationDegrees,
  bool mirrored = false,
  int maxSide = 480,
}) {
  if (width < 32 || height < 32 || planes.isEmpty) return null;
  final longSide = width > height ? width : height;
  final step = (longSide + maxSide - 1) ~/ maxSide;
  final sampledW = width ~/ step;
  final sampledH = height ~/ step;
  final turned = rotationDegrees == 90 || rotationDegrees == 270;
  final outW = turned ? sampledH : sampledW;
  final outH = turned ? sampledW : sampledH;
  final rgb = Uint8List(outW * outH * 3);
  final first = planes.first;
  var out = 0;
  for (var y = 0; y < outH; y++) {
    for (var x = 0; x < outW; x++) {
      final ux = mirrored ? outW - 1 - x : x;
      final (sx, sy) = switch (rotationDegrees) {
        90 => (y, sampledH - 1 - ux),
        180 => (sampledW - 1 - ux, sampledH - 1 - y),
        270 => (sampledW - 1 - y, ux),
        _ => (ux, y),
      };
      final px = sx * step;
      final py = sy * step;
      if (!android && planes.length == 1) {
        // iOS BGRA8888
        final i = py * first.bytesPerRow + px * 4;
        if (i + 2 >= first.bytes.length) return null;
        rgb[out++] = first.bytes[i + 2];
        rgb[out++] = first.bytes[i + 1];
        rgb[out++] = first.bytes[i];
        continue;
      }
      final yIndex = py * first.bytesPerRow + px;
      final int uIndex, vIndex;
      final Uint8List uBytes, vBytes;
      if (planes.length >= 3) {
        final u = planes[1], v = planes[2];
        uBytes = u.bytes;
        vBytes = v.bytes;
        uIndex = (py >> 1) * u.bytesPerRow + (px >> 1) * u.bytesPerPixel;
        vIndex = (py >> 1) * v.bytesPerRow + (px >> 1) * v.bytesPerPixel;
      } else {
        // Android single-plane NV21: interleaved V,U follows the luma plane.
        uBytes = vBytes = first.bytes;
        vIndex = first.bytesPerRow * height +
            (py >> 1) * first.bytesPerRow +
            (px & ~1);
        uIndex = vIndex + 1;
      }
      if (yIndex >= first.bytes.length ||
          uIndex >= uBytes.length ||
          vIndex >= vBytes.length) {
        return null;
      }
      final luma = first.bytes[yIndex];
      final u = uBytes[uIndex] - 128;
      final v = vBytes[vIndex] - 128;
      rgb[out++] = (luma + 1.402 * v).round().clamp(0, 255);
      rgb[out++] = (luma - 0.344136 * u - 0.714136 * v).round().clamp(0, 255);
      rgb[out++] = (luma + 1.772 * u).round().clamp(0, 255);
    }
  }
  return (rgb: rgb, width: outW, height: outH);
}

/// Keeps frames from the whole challenge within the server's limit. Frames
/// that show a completed movement or closing eyes are [key] frames; when full,
/// the oldest ordinary frame makes room.
class LivenessFrameBuffer<T> {
  LivenessFrameBuffer({this.capacity = 40});

  final int capacity;
  final List<({T frame, bool key})> _items = [];

  int get length => _items.length;
  List<T> get frames => [for (final item in _items) item.frame];

  void add(T frame, {bool key = false}) {
    _items.add((frame: frame, key: key));
    if (_items.length <= capacity) return;
    // Never drop the first frame: the server measures head turns from it.
    final ordinary = _items.indexWhere((item) => !item.key, 1);
    _items.removeAt(ordinary < 0 ? 1 : ordinary);
  }

  void clear() => _items.clear();
}
