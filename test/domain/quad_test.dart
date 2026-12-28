import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Quad.ordered sorts arbitrary points to TL,TR,BR,BL', () {
    final q = Quad.ordered(const [Offset(90, 95), Offset(10, 5), Offset(5, 90), Offset(95, 8)]);
    expect(q.pts, const [Offset(10, 5), Offset(95, 8), Offset(90, 95), Offset(5, 90)]);
  });

  test('Quad.ordered rejects anything but 4 points', () {
    expect(() => Quad.ordered(const [Offset(0, 0), Offset(1, 1)]), throwsArgumentError);
  });

  test('diagonal is TL→BR distance', () {
    final q = Quad.ordered(const [Offset(0, 0), Offset(30, 0), Offset(30, 40), Offset(0, 40)]);
    expect(q.diagonal, closeTo(50, 1e-9));
  });

  test('shiftRatio is mean corner distance divided by diagonal', () {
    final a = Quad.ordered(const [Offset(0, 0), Offset(30, 0), Offset(30, 40), Offset(0, 40)]);
    final b = Quad.ordered(const [Offset(5, 0), Offset(35, 0), Offset(35, 40), Offset(5, 40)]);
    expect(a.shiftRatio(b), closeTo(5 / 50, 1e-9));
    expect(a.shiftRatio(a), 0);
  });

  test('equal quads compare equal', () {
    final a = Quad.ordered(const [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)]);
    final b = Quad.ordered(const [Offset(1, 1), Offset(0, 0), Offset(0, 1), Offset(1, 0)]);
    expect(a, b);
  });
}
