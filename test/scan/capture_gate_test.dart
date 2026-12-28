import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/scan/capture_gate.dart';
import 'package:flutter_test/flutter_test.dart';

final pageA = Quad.ordered(const [Offset(100, 100), Offset(500, 110), Offset(490, 680), Offset(95, 670)]);
// geser ~20% diagonal (diagonal ≈ 700) → 140 px
final pageB = Quad.ordered(const [Offset(240, 100), Offset(640, 110), Offset(630, 680), Offset(235, 670)]);

/// Memberi [n] frame (100 ms per frame) ke gate, mengembalikan semua state.
class Feeder {
  Feeder(this.gate);
  final CaptureGate gate;
  Duration t = Duration.zero;
  List<GateState> feed(int n, {Quad? quad, double sharp = 200, double motion = 0.1, bool noQuad = false}) {
    final out = <GateState>[];
    for (var i = 0; i < n; i++) {
      t += const Duration(milliseconds: 100);
      out.add(gate.update(FrameReading(quad: noQuad ? null : (quad ?? pageA), sharpness: sharp, motion: motion, t: t)));
    }
    return out;
  }
}

int fires(List<GateState> s) => s.where((e) => e.fire).length;

void main() {
  late CaptureGate gate;
  late Feeder f;
  setUp(() {
    gate = CaptureGate(sharpThreshold: 100, motionThreshold: 0.35, stillFrames: 5, focusFrames: 3);
    f = Feeder(gate);
  });

  test('fires only when edge+focus+still+sharp', () {
    final s = f.feed(6);
    expect(fires(s), 1);
    final fired = s.firstWhere((e) => e.fire);
    expect(fired.edge && fired.focus && fired.still && fired.ready, isTrue);
  });

  test('fires on the first frame all conditions hold, not before', () {
    final s = f.feed(6);
    // still butuh 5 frame berturut; fokus 3 frame → frame ke-5 (index 4)
    expect(s.indexWhere((e) => e.fire), 4);
    expect(s.take(4).any((e) => e.ready), isFalse);
  });

  test('never fires while blurry, even with manual request', () {
    gate.requestManual();
    final s = f.feed(100, sharp: 60);
    expect(fires(s), 0);
    expect(s.any((e) => e.focus), isFalse);
  });

  test('never fires while shaking', () {
    final s = f.feed(50, motion: 0.9);
    expect(fires(s), 0);
    expect(s.last.still, isFalse);
    expect(s.last.hint, GateHint.shaky);
  });

  test('never fires without a document edge', () {
    final s = f.feed(50, noQuad: true);
    expect(fires(s), 0);
    expect(s.last.edge, isFalse);
  });

  test('focus requires plateau: rising sharpness does not count', () {
    final states = <GateState>[];
    for (final v in <double>[120, 140, 160, 180, 200]) {
      states.addAll(f.feed(1, sharp: v)); // tiap frame naik > 10%
    }
    expect(states.any((e) => e.focus), isFalse);
    final plateau = f.feed(3, sharp: 205); // naik < 10% selama 3 frame
    expect(plateau.last.focus, isTrue);
  });

  test('auto off: ready but no fire until requestManual', () {
    gate.setAuto(false);
    final s = f.feed(20);
    expect(s.last.ready, isTrue);
    expect(fires(s), 0);
    gate.requestManual();
    expect(fires(f.feed(1)), 1);
  });

  test('manual request waits then fires once sharp', () {
    gate.setAuto(false);
    gate.requestManual();
    final blurry = f.feed(10, sharp: 50);
    expect(fires(blurry), 0);
    final sharp = f.feed(10);
    expect(fires(sharp), 1);
  });

  test('manual request is consumed by one capture', () {
    gate.setAuto(false);
    gate.requestManual();
    expect(fires(f.feed(10)), 1);
    f.feed(3, motion: 0.9); // re-arm
    expect(fires(f.feed(20)), 0);
  });

  test('does not fire twice on same still page', () {
    final s = f.feed(60);
    expect(fires(s), 1);
    expect(s.last.hint, GateHint.nextPage);
  });

  test('re-arms after motion', () {
    expect(fires(f.feed(10)), 1);
    f.feed(3, motion: 0.9);
    expect(fires(f.feed(10)), 1);
  });

  test('re-arms after quad shift > 15%', () {
    expect(fires(f.feed(10)), 1);
    expect(fires(f.feed(10, quad: pageB)), 1);
  });

  test('does not re-arm for small quad jitter (< 15%)', () {
    final jitter = Quad.ordered(const [Offset(110, 100), Offset(510, 110), Offset(500, 680), Offset(105, 670)]);
    expect(fires(f.feed(10)), 1);
    expect(fires(f.feed(20, quad: jitter)), 0);
  });

  test('re-arms after paper removed (no quad)', () {
    expect(fires(f.feed(10)), 1);
    f.feed(3, noQuad: true);
    expect(fires(f.feed(10)), 1);
  });

  test('reports lowLight after 4s locked without sharpness', () {
    final s = f.feed(39, sharp: 60);
    expect(s.last.hint, GateHint.focusing);
    expect(f.feed(2, sharp: 60).last.hint, GateHint.lowLight);
  });

  test('hint noEdge after 5s without quad', () {
    expect(f.feed(49, noQuad: true).last.hint, GateHint.searching);
    expect(f.feed(2, noQuad: true).last.hint, GateHint.noEdge);
  });

  test('sharpness01 puts threshold at 0.7 and clamps to 1', () {
    expect(f.feed(1, sharp: 100).last.sharpness01, closeTo(0.7, 1e-9));
    expect(f.feed(1, sharp: 1000).last.sharpness01, 1.0);
    expect(f.feed(1, sharp: 0).last.sharpness01, 0.0);
  });
}
