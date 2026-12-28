import '../domain/quad.dart';

/// Satu pembacaan per frame kamera.
class FrameReading {
  const FrameReading({required this.quad, required this.sharpness, required this.motion, required this.t});

  /// Tepi dokumen di frame ini (null = tidak ketemu).
  final Quad? quad;

  /// Varian Laplacian di area dokumen (makin besar makin tajam).
  final double sharpness;

  /// Besar gerakan HP dari accelerometer (m/s², rata-rata 300 ms).
  final double motion;

  /// Waktu frame sejak kamera dibuka.
  final Duration t;
}

enum GateHint { searching, focusing, shaky, ready, lowLight, noEdge, nextPage }

class GateState {
  const GateState({
    required this.edge,
    required this.focus,
    required this.still,
    required this.ready,
    required this.sharpness01,
    required this.hint,
    required this.fire,
  });

  final bool edge, focus, still, ready;

  /// 0..1 untuk meter; ambang tajam ada di 0.7.
  final double sharpness01;
  final GateHint hint;

  /// true tepat satu kali: saatnya menjepret.
  final bool fire;
}

/// Aturan jepret: hanya jika Tepi ✓, Fokus ✓, Diam ✓ dan ketajaman ≥ ambang.
///
/// "Fokus" adalah proksi (plugin kamera tidak memberi status autofocus):
/// ketajaman ≥ ambang selama [focusFrames] frame berturut dan tidak naik
/// lebih dari 10% dari frame sebelumnya (fokus sudah konvergen).
class CaptureGate {
  CaptureGate({
    this.sharpThreshold = 120,
    this.motionThreshold = 0.35,
    this.stillFrames = 5,
    this.focusFrames = 3,
    this.lowLightAfter = const Duration(seconds: 4),
    this.noEdgeAfter = const Duration(seconds: 5),
    this.rearmShift = 0.15,
  });

  final double sharpThreshold;
  final double motionThreshold;
  final int stillFrames;
  final int focusFrames;
  final Duration lowLightAfter;
  final Duration noEdgeAfter;
  final double rearmShift;

  bool _auto = true;
  bool _manual = false;
  bool _armed = true;
  Quad? _capturedQuad;

  int _stillCount = 0;
  int _focusCount = 0;
  double? _prevSharp;
  Duration? _edgeSince;
  Duration? _noEdgeSince;

  void setAuto(bool on) => _auto = on;
  bool get auto => _auto;

  /// Shutter ditekan: jepret begitu syarat terpenuhi (tidak pernah buram).
  void requestManual() => _manual = true;
  bool get manualPending => _manual;

  /// Dipanggil setelah foto berhasil diambil; reset penghitung waktu petunjuk.
  void didCapture() {
    _edgeSince = null;
    _noEdgeSince = null;
  }

  GateState update(FrameReading r) {
    final edge = r.quad != null;

    // Diam
    if (r.motion < motionThreshold) {
      _stillCount++;
    } else {
      _stillCount = 0;
    }
    final still = _stillCount >= stillFrames;

    // Fokus (plateau ketajaman)
    final prev = _prevSharp;
    final plateau = prev == null || prev <= 0 || r.sharpness <= prev * 1.10;
    if (r.sharpness >= sharpThreshold && plateau) {
      _focusCount++;
    } else {
      _focusCount = 0;
    }
    _prevSharp = r.sharpness;
    final focus = _focusCount >= focusFrames;

    // Re-arm setelah jepret: gerakan, quad hilang, atau quad bergeser > rearmShift.
    if (!_armed) {
      final moved = r.motion >= motionThreshold;
      final cq = _capturedQuad;
      final shifted = r.quad != null && cq != null && cq.shiftRatio(r.quad!) > rearmShift;
      if (moved || !edge || shifted) {
        _armed = true;
        _capturedQuad = null;
      }
    }

    // Timer petunjuk
    if (edge) {
      _noEdgeSince = null;
      _edgeSince ??= r.t;
    } else {
      _edgeSince = null;
      _noEdgeSince ??= r.t;
    }

    final ready = edge && focus && still;
    final fire = ready && _armed && (_auto || _manual);
    if (fire) {
      _armed = false;
      _manual = false;
      _capturedQuad = r.quad;
      _edgeSince = r.t;
    }

    GateHint hint;
    if (!edge) {
      hint = (r.t - _noEdgeSince!) >= noEdgeAfter ? GateHint.noEdge : GateHint.searching;
    } else if (ready) {
      hint = (_armed || fire) ? GateHint.ready : GateHint.nextPage;
    } else if (!_armed) {
      hint = GateHint.nextPage;
    } else if (r.motion >= motionThreshold) {
      hint = GateHint.shaky;
    } else if ((r.t - _edgeSince!) >= lowLightAfter) {
      hint = GateHint.lowLight;
    } else {
      hint = GateHint.focusing;
    }
    if (ready) _edgeSince = r.t; // lowLight hanya dihitung selama belum tajam

    return GateState(
      edge: edge,
      focus: focus,
      still: still,
      ready: ready,
      sharpness01: clamp01(r.sharpness / (sharpThreshold / 0.7)),
      hint: hint,
      fire: fire,
    );
  }
}
