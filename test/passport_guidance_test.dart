import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_identity_flutter/src/widgets.dart';

void main() {
  const line1 = 'PCSDNAHMED<ALAMIN<AHMED<ALAMIN<<<<<<<<<<<<<<';
  const line2 = 'P090119137SDN8307093M3202160<<<<<<<<<<<<<<<0';

  test('code lines are recognized when filler characters are lost', () {
    expect(hasPassportTd3Mrz('$line1\n$line2'), isTrue);
    expect(
        hasPassportTd3Mrz(
            'PCSDNAHMED<ALAMIN<AHMED\nP090119137SDN8307093M3202160«'),
        isTrue);
  });

  test('both code lines are still required', () {
    expect(hasPassportTd3Mrz(line1), isFalse);
    expect(hasPassportTd3Mrz(line2), isFalse);
    expect(hasPassportTd3Mrz('PASSPORT REPUBLIC OF THE SUDAN\n23-09-1983'),
        isFalse);
  });

  test('in frame uses only the text inside the guide', () {
    const frame = Rect.fromLTWH(100, 400, 800, 560);
    const outside = Rect.fromLTWH(0, 0, 1000, 200);
    const name = Rect.fromLTWH(350, 450, 450, 60);
    const code = Rect.fromLTWH(140, 850, 720, 80);
    expect(documentTextInFrame([outside, name, code], frame),
        name.expandToInclude(code));
    expect(documentTextInFrame([outside], frame), isNull);
    expect(documentTextInFrame([name], frame), isNull);
  });
}
