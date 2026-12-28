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

/// presisi: aturan jepret sama dengan manual (tanpa tepi, tanpa jepret sendiri);
/// hasilnya potongan yang dijahit (lihat stitcher.dart).
enum CaptureMode { auto, manual, presisi }

/// Aturan jepret: hanya jika (Tepi ✓ — mode Otomatis saja), Fokus ✓, Diam ✓.
///
/// "Fokus" adalah proksi (plugin kamera tidak memberi status autofocus):
/// selama [focusFrames] frame berturut skor ketajaman ≥ ambang efektif dan
/// tidak naik > 10% dari frame sebelumnya (fokus sudah konvergen).
/// Ambang efektif = max([sharpThreshold], [relative] × skor tertinggi dalam
/// [peakWindow] terakhir) — adaptif terhadap halaman bertulisan banyak/sedikit.
///
/// Mode Manual: tepi tidak disyaratkan dan tidak pernah jepret sendiri;
/// hanya [requestManual] (shutter), tetap menunggu tajam.
class CaptureGate {
  CaptureGate({
    this.sharpThreshold = 600,
    this.relative = 0.85,
    this.peakWindow = const Duration(seconds: 3),
    this.motionThreshold = 0.35,
    this.stillFrames = 5,
    this.focusFrames = 3,
    this.lowLightAfter = const Duration(seconds: 4),
    this.noEdgeAfter = const Duration(seconds: 5),
    this.rearmShift = 0.15,
  });

  final double sharpThreshold;
  final double relative;
  final Duration peakWindow;
  final double motionThreshold;
  final int stillFrames;
  final int focusFrames;
  final Duration lowLightAfter;
  final Duration noEdgeAfter;
  final double rearmShift;

  CaptureMode _mode = CaptureMode.auto;
  bool _autoFire = true;
  bool _manual = false;
  bool _armed = true;
  Quad? _capturedQuad;

  int _stillCount = 0;
  int _focusCount = 0;
  double? _prevSharp;
  final _recent = <(Duration, double)>[];
  Duration? _edgeSince;
  Duration? _noEdgeSince;
  Duration? _unsharpSince;

  CaptureMode get mode => _mode;
  void setMode(CaptureMode m) {
    _mode = m;
    _manual = false;
    _armed = true;
    _capturedQuad = null;
    _unsharpSince = null;
  }

  /// Jepret sendiri di mode Otomatis (default true).
  void setAuto(bool on) => _autoFire = on;
  bool get auto => _mode == CaptureMode.auto && _autoFire;

  /// Shutter ditekan: jepret begitu syarat terpenuhi (tidak pernah buram).
  void requestManual() => _manual = true;
  bool get manualPending => _manual;

  /// Dipanggil setelah foto berhasil diambil; reset penghitung waktu petunjuk.
  void didCapture() {
    _edgeSince = null;
    _noEdgeSince = null;
    _unsharpSince = null;
  }

  double _threshold(FrameReading r) {
    _recent
      ..add((r.t, r.sharpness))
      ..removeWhere((e) => r.t - e.$1 > peakWindow);
    final peak = _recent.map((e) => e.$2).reduce((a, b) => a > b ? a : b);
    return peak * relative > sharpThreshold ? peak * relative : sharpThreshold;
  }

  GateState update(FrameReading r) {
    final manualMode = _mode != CaptureMode.auto;
    final edge = r.quad != null;
    final thr = _threshold(r);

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
    if (r.sharpness >= thr && plateau) {
      _focusCount++;
    } else {
      _focusCount = 0;
    }
    _prevSharp = r.sharpness;
    final focus = _focusCount >= focusFrames;

    // Re-arm (mode Otomatis) setelah jepret: gerakan, quad hilang, atau quad bergeser > rearmShift.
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
    _unsharpSince ??= r.t;

    final ready = (manualMode || edge) && focus && still;
    final fire = manualMode ? (ready && _manual) : (ready && _armed && (_autoFire || _manual));
    if (fire) {
      _armed = manualMode;
      _manual = false;
      _capturedQuad = r.quad;
      _edgeSince = r.t;
    }

    GateHint hint;
    if (manualMode) {
      if (ready) {
        hint = GateHint.ready;
      } else if (r.motion >= motionThreshold) {
        hint = GateHint.shaky;
      } else if ((r.t - _unsharpSince!) >= lowLightAfter) {
        hint = GateHint.lowLight;
      } else {
        hint = GateHint.focusing;
      }
    } else if (!edge) {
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
    if (ready) {
      _edgeSince = r.t; // lowLight hanya dihitung selama belum tajam
      _unsharpSince = r.t;
    }

    return GateState(
      edge: edge,
      focus: focus,
      still: still,
      ready: ready,
      sharpness01: clamp01(r.sharpness / (thr / 0.7)),
      hint: hint,
      fire: fire,
    );
  }
}
