import 'dart:typed_data';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/scan/frame_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../test_helpers.dart';

void main() {
  test('sharp image scores much higher than blurred', () {
    final s = sharpness(gray(syntheticDoc()), null);
    final b = sharpness(gray(syntheticDoc(blur: true)), null);
    expect(s, greaterThan(3 * b));
  });

  test('sharpness inside roi ignores the background', () {
    final g = gray(syntheticDoc());
    final roi = Quad.ordered(syntheticCorners());
    expect(sharpness(g, roi), greaterThan(0));
  });

  test('finds 4-corner quad of tilted paper within 3% of truth', () {
    final q = findDocumentQuad(gray(syntheticDoc()));
    expect(q, isNotNull);
    final truth = Quad.ordered(syntheticCorners());
    expect(truth.shiftRatio(q!), lessThan(0.03));
  });

  test('finds quad at other tilt angles', () {
    for (final deg in <double>[-15, 0, 20]) {
      final q = findDocumentQuad(gray(syntheticDoc(rotDeg: deg)));
      expect(q, isNotNull, reason: 'rot $deg');
      expect(Quad.ordered(syntheticCorners(rotDeg: deg)).shiftRatio(q!), lessThan(0.03), reason: 'rot $deg');
    }
  });

  test('returns null for low contrast white-on-white', () {
    expect(findDocumentQuad(gray(syntheticDoc(lowContrast: true))), isNull);
  });

  test('returns null for empty frame', () {
    final m = cv.Mat.zeros(480, 640, cv.MatType.CV_8UC1)..setTo(cv.Scalar.all(90));
    expect(findDocumentQuad(m), isNull);
  });

  test('analyzeYuv handles row stride and returns quad in frame coordinates', () {
    const w = 1280, h = 960, stride = 1344;
    final g = gray(syntheticDoc());
    final y = Uint8List(stride * h);
    final src = g.data;
    for (var r = 0; r < h; r++) {
      y.setRange(r * stride, r * stride + w, src, r * w);
    }
    final res = analyzeYuv(y, w, h, stride);
    expect(res.quad, isNotNull);
    expect(Quad.ordered(syntheticCorners()).shiftRatio(res.quad!), lessThan(0.03));
    expect(res.sharpness, greaterThan(0));
  });
}
