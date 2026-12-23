import 'dart:math' as math;
import 'dart:typed_data';

/// Minimal, zero-dependency pure-Dart Baseline Sequential DCT JPEG (JFIF) encoder
/// for compact liveness frame uploads without adding external image packages.
class BaselineJpegEncoder {
  static const List<int> _zigzag = [
    0, 1, 5, 6, 14, 15, 27, 28,
    2, 4, 7, 13, 16, 26, 29, 42,
    3, 8, 12, 17, 25, 30, 41, 43,
    9, 11, 18, 24, 31, 40, 44, 53,
    10, 19, 23, 32, 39, 45, 52, 54,
    20, 22, 33, 38, 46, 51, 55, 60,
    21, 34, 37, 47, 50, 56, 59, 61,
    35, 36, 48, 49, 57, 58, 62, 63,
  ];

  // Standard ITU-T T.81 Annex K luminance & chrominance quantization tables
  static const List<int> _stdLuminanceQuant = [
    16, 11, 10, 16, 24, 40, 51, 61,
    12, 12, 14, 19, 26, 58, 60, 55,
    14, 13, 16, 24, 40, 57, 69, 56,
    14, 17, 22, 29, 51, 87, 80, 62,
    18, 22, 37, 56, 68, 109, 103, 77,
    24, 35, 55, 64, 81, 104, 113, 92,
    49, 64, 78, 87, 103, 121, 120, 101,
    72, 92, 95, 98, 112, 100, 103, 99,
  ];

  static const List<int> _stdChrominanceQuant = [
    17, 18, 24, 47, 99, 99, 99, 99,
    18, 21, 26, 66, 99, 99, 99, 99,
    24, 26, 56, 99, 99, 99, 99, 99,
    47, 66, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
  ];

  // Standard ITU-T T.81 Annex K Huffman tables
  static const List<int> _dcLumBits = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0];
  static const List<int> _dcLumVals = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];

  static const List<int> _dcChromBits = [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0];
  static const List<int> _dcChromVals = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];

  static const List<int> _acLumBits = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125];
  static const List<int> _acLumVals = [
    0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07,
    0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, 0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0,
    0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28,
    0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49,
    0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
    0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
    0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7,
    0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5,
    0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2,
    0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
    0xf9, 0xfa,
  ];

  static const List<int> _acChromBits = [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 119];
  static const List<int> _acChromVals = [
    0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71,
    0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91, 0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0,
    0x15, 0x62, 0x72, 0xd1, 0x0a, 0x16, 0x24, 0x34, 0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26,
    0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48,
    0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68,
    0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87,
    0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5,
    0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3,
    0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda,
    0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
    0xf9, 0xfa,
  ];

  static final List<double> _cosTable = _buildCosTable();
  static final List<int> _dcLumCodes = _buildHuffCodes(_dcLumBits, _dcLumVals);
  static final List<int> _dcLumLens = _buildHuffLens(_dcLumBits, _dcLumVals);
  static final List<int> _dcChromCodes = _buildHuffCodes(_dcChromBits, _dcChromVals);
  static final List<int> _dcChromLens = _buildHuffLens(_dcChromBits, _dcChromVals);
  static final List<int> _acLumCodes = _buildHuffCodes(_acLumBits, _acLumVals);
  static final List<int> _acLumLens = _buildHuffLens(_acLumBits, _acLumVals);
  static final List<int> _acChromCodes = _buildHuffCodes(_acChromBits, _acChromVals);
  static final List<int> _acChromLens = _buildHuffLens(_acChromBits, _acChromVals);

  static List<double> _buildCosTable() {
    final t = List<double>.filled(64, 0);
    for (var u = 0; u < 8; u++) {
      final scale = u == 0 ? 1.0 / math.sqrt(8.0) : 0.5;
      for (var x = 0; x < 8; x++) {
        t[u * 8 + x] = scale * math.cos(((2 * x + 1) * u * math.pi) / 16.0);
      }
    }
    return t;
  }

  static List<int> _buildHuffCodes(List<int> bits, List<int> vals) {
    final codes = List<int>.filled(256, 0);
    var code = 0;
    var k = 0;
    for (var len = 1; len <= 16; len++) {
      for (var i = 0; i < bits[len - 1]; i++) {
        codes[vals[k++]] = code++;
      }
      code <<= 1;
    }
    return codes;
  }

  static List<int> _buildHuffLens(List<int> bits, List<int> vals) {
    final lens = List<int>.filled(256, 0);
    var k = 0;
    for (var len = 1; len <= 16; len++) {
      for (var i = 0; i < bits[len - 1]; i++) {
        lens[vals[k++]] = len;
      }
    }
    return lens;
  }

  static List<int> _scaleQuantTable(List<int> base, int quality) {
    final q = quality.clamp(1, 100);
    final sf = q < 50 ? (5000 ~/ q) : (200 - q * 2);
    final out = List<int>.filled(64, 1);
    for (var i = 0; i < 64; i++) {
      out[i] = ((base[i] * sf + 50) ~/ 100).clamp(1, 255);
    }
    return out;
  }

  /// Encodes an interleaved RGB (`3 * width * height` bytes) image into a
  /// Baseline Sequential DCT JPEG (JFIF, 4:4:4) byte buffer.
  static Uint8List encodeRgb(
    Uint8List rgb, {
    required int width,
    required int height,
    int quality = 75,
  }) {
    if (width <= 0 || height <= 0 || rgb.length < width * height * 3) {
      throw ArgumentError('Invalid RGB buffer dimensions for JPEG encoding.');
    }

    final yQuant = _scaleQuantTable(_stdLuminanceQuant, quality);
    final cQuant = _scaleQuantTable(_stdChrominanceQuant, quality);
    final out = BytesBuilder(copy: false);

    void writeU16(int v) {
      out.addByte((v >> 8) & 0xff);
      out.addByte(v & 0xff);
    }

    // SOI
    out.addByte(0xff);
    out.addByte(0xd8);

    // APP0 (JFIF)
    out.add(const [
      0xff, 0xe0, 0x00, 0x10,
      0x4a, 0x46, 0x49, 0x46, 0x00, // "JFIF\0"
      0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00,
    ]);

    // DQT (tables 0 and 1 in zigzag order)
    void writeDqt(int tableId, List<int> table) {
      out.addByte(0xff);
      out.addByte(0xdb);
      writeU16(67);
      out.addByte(tableId & 0x0f);
      final zz = Uint8List(64);
      for (var i = 0; i < 64; i++) {
        zz[_zigzag[i]] = table[i];
      }
      out.add(zz);
    }

    writeDqt(0, yQuant);
    writeDqt(1, cQuant);

    // SOF0 (Baseline DCT, 8-bit, 3 components, 4:4:4)
    out.addByte(0xff);
    out.addByte(0xc0);
    writeU16(17);
    out.addByte(8);
    writeU16(height);
    writeU16(width);
    out.addByte(3);
    out.add(const [1, 0x11, 0]); // Y
    out.add(const [2, 0x11, 1]); // Cb
    out.add(const [3, 0x11, 1]); // Cr

    // DHT
    void writeDht(int tableClassAndId, List<int> bits, List<int> vals) {
      out.addByte(0xff);
      out.addByte(0xc4);
      writeU16(2 + 1 + 16 + vals.length);
      out.addByte(tableClassAndId);
      out.add(bits);
      out.add(vals);
    }

    writeDht(0x00, _dcLumBits, _dcLumVals);
    writeDht(0x10, _acLumBits, _acLumVals);
    writeDht(0x01, _dcChromBits, _dcChromVals);
    writeDht(0x11, _acChromBits, _acChromVals);

    // SOS
    out.addByte(0xff);
    out.addByte(0xda);
    writeU16(12);
    out.addByte(3);
    out.add(const [1, 0x00, 2, 0x11, 3, 0x11]);
    out.add(const [0x00, 0x3f, 0x00]);

    // Bitstream writer with 0xFF byte stuffing
    var bitBuf = 0;
    var bitCount = 0;

    void writeBits(int code, int len) {
      bitBuf = (bitBuf << len) | (code & ((1 << len) - 1));
      bitCount += len;
      while (bitCount >= 8) {
        bitCount -= 8;
        final b = (bitBuf >> bitCount) & 0xff;
        out.addByte(b);
        if (b == 0xff) out.addByte(0x00);
      }
    }

    final yBlock = Float64List(64);
    final cbBlock = Float64List(64);
    final crBlock = Float64List(64);
    final tmp = Float64List(64);
    final du = Int32List(64);

    int encodeBlock(
      Float64List block,
      List<int> quant,
      int prevDc,
      List<int> dcCodes,
      List<int> dcLens,
      List<int> acCodes,
      List<int> acLens,
    ) {
      // Separable 2D DCT: rows then columns
      for (var r = 0; r < 8; r++) {
        final rowOff = r * 8;
        for (var u = 0; u < 8; u++) {
          final cOff = u * 8;
          var sum = 0.0;
          for (var x = 0; x < 8; x++) {
            sum += block[rowOff + x] * _cosTable[cOff + x];
          }
          tmp[rowOff + u] = sum;
        }
      }
      for (var v = 0; v < 8; v++) {
        final cOff = v * 8;
        for (var u = 0; u < 8; u++) {
          var sum = 0.0;
          for (var y = 0; y < 8; y++) {
            sum += tmp[y * 8 + u] * _cosTable[cOff + y];
          }
          final idx = v * 8 + u;
          du[_zigzag[idx]] = (sum / quant[idx]).round();
        }
      }

      // DC coefficient
      final dc = du[0];
      final diff = dc - prevDc;
      if (diff == 0) {
        writeBits(dcCodes[0], dcLens[0]);
      } else {
        final absVal = diff < 0 ? -diff : diff;
        final cat = absVal.bitLength;
        writeBits(dcCodes[cat], dcLens[cat]);
        writeBits(diff < 0 ? diff + (1 << cat) - 1 : diff, cat);
      }

      // AC coefficients
      var lastNonZero = 63;
      while (lastNonZero > 0 && du[lastNonZero] == 0) {
        lastNonZero--;
      }
      if (lastNonZero == 0) {
        writeBits(acCodes[0x00], acLens[0x00]); // EOB
        return dc;
      }

      var i = 1;
      while (i <= lastNonZero) {
        var zeroRun = 0;
        while (du[i] == 0 && i <= lastNonZero) {
          zeroRun++;
          i++;
        }
        while (zeroRun >= 16) {
          writeBits(acCodes[0xf0], acLens[0xf0]); // ZRL
          zeroRun -= 16;
        }
        final val = du[i];
        final absVal = val < 0 ? -val : val;
        final cat = absVal.bitLength;
        final sym = (zeroRun << 4) | cat;
        writeBits(acCodes[sym], acLens[sym]);
        writeBits(val < 0 ? val + (1 << cat) - 1 : val, cat);
        i++;
      }
      if (lastNonZero != 63) {
        writeBits(acCodes[0x00], acLens[0x00]); // EOB
      }
      return dc;
    }

    var dcY = 0;
    var dcCb = 0;
    var dcCr = 0;

    for (var by = 0; by < height; by += 8) {
      for (var bx = 0; bx < width; bx += 8) {
        var k = 0;
        for (var dy = 0; dy < 8; dy++) {
          final py = (by + dy) < height ? (by + dy) : (height - 1);
          final rowOff = py * width * 3;
          for (var dx = 0; dx < 8; dx++) {
            final px = (bx + dx) < width ? (bx + dx) : (width - 1);
            final p = rowOff + px * 3;
            final r = rgb[p];
            final g = rgb[p + 1];
            final b = rgb[p + 2];
            yBlock[k] = 0.299 * r + 0.587 * g + 0.114 * b - 128.0;
            cbBlock[k] = -0.168736 * r - 0.331264 * g + 0.5 * b;
            crBlock[k] = 0.5 * r - 0.418688 * g - 0.081312 * b;
            k++;
          }
        }
        dcY = encodeBlock(yBlock, yQuant, dcY, _dcLumCodes, _dcLumLens, _acLumCodes, _acLumLens);
        dcCb = encodeBlock(cbBlock, cQuant, dcCb, _dcChromCodes, _dcChromLens, _acChromCodes, _acChromLens);
        dcCr = encodeBlock(crBlock, cQuant, dcCr, _dcChromCodes, _dcChromLens, _acChromCodes, _acChromLens);
      }
    }

    // Pad remaining bits with 1s
    if (bitCount > 0) {
      writeBits((1 << (8 - bitCount)) - 1, 8 - bitCount);
    }

    // EOI
    out.addByte(0xff);
    out.addByte(0xd9);
    return out.toBytes();
  }
}
