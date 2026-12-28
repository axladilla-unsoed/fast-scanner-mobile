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

  test('sharpness01 puts threshold at 0.7, peak is above the line, clamps 0..1', () {
    expect(f.feed(1, sharp: 100).last.sharpness01, closeTo(0.7, 1e-9));
    final atPeak = f.feed(1, sharp: 1000).last.sharpness01;
    expect(atPeak, greaterThan(0.7));
    expect(atPeak, lessThanOrEqualTo(1.0));
    expect(f.feed(1, sharp: 500).last.sharpness01, lessThan(0.7)); // < 85% puncak
    expect(f.feed(1, sharp: 0).last.sharpness01, 0.0);
  });

  group('adaptive sharpness (v2)', () {
    late CaptureGate g;
    late Feeder ff;
    setUp(() {
      g = CaptureGate(sharpThreshold: 600, relative: 0.85, peakWindow: const Duration(seconds: 3));
      ff = Feeder(g);
    });

    test('sparse page with low but stable score still fires', () {
      expect(fires(ff.feed(8, sharp: 700)), 1);
    });

    test('below floor never fires even if stable', () {
      expect(fires(ff.feed(40, sharp: 550)), 0);
    });

    test('score well under recent peak (focus drifted) does not fire', () {
      g.setMode(CaptureMode.manual); // manual: tidak auto-fire, uji ready saja
      ff.feed(3, sharp: 1600, motion: 0.9); // puncak saat bergerak
      final s = ff.feed(8, sharp: 900); // diam tapi jauh di bawah 85% puncak
      expect(s.any((e) => e.focus), isFalse);
    });

    test('peak expires after the window so a new page can focus', () {
      g.setMode(CaptureMode.manual);
      ff.feed(3, sharp: 1600, motion: 0.9);
      final s = ff.feed(40, sharp: 900); // > 3 dtk kemudian puncak lama terlupa
      expect(s.last.focus, isTrue);
    });
  });

  for (final mode in [CaptureMode.manual, CaptureMode.presisi]) {
    group('${mode.name} mode (manual rules)', () {
      test('never fires by itself even when everything is ready', () {
        gate.setMode(mode);
        final s = f.feed(30);
        expect(s.last.ready, isTrue);
        expect(fires(s), 0);
      });

      test('does not require a document edge', () {
        gate.setMode(mode);
        gate.requestManual();
        final s = f.feed(10, noQuad: true);
        expect(fires(s), 1);
        expect(s.firstWhere((e) => e.fire).edge, isFalse);
      });

      test('shutter request waits for sharp, also in manual', () {
        gate.setMode(mode);
        gate.requestManual();
        expect(fires(f.feed(20, sharp: 50, noQuad: true)), 0);
        expect(fires(f.feed(10, noQuad: true)), 1);
      });

      test('second shutter press on the same still page fires again', () {
        gate.setMode(mode);
        gate.requestManual();
        expect(fires(f.feed(10, noQuad: true)), 1);
        gate.requestManual();
        expect(fires(f.feed(3, noQuad: true)), 1);
      });

      test('no searching/noEdge hint in manual', () {
        gate.setMode(mode);
        final s = f.feed(60, sharp: 50, noQuad: true);
        expect(s.map((e) => e.hint).toSet().intersection({GateHint.searching, GateHint.noEdge}), isEmpty);
      });
    });
  }
}
