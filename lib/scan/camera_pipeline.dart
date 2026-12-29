import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../domain/quad.dart';
import '../domain/scan_page.dart';
import 'capture_gate.dart';
import 'frame_analyzer.dart';
import 'image_processor.dart';
import 'stitcher.dart';

/// Sumber frame kamera + jepret. Quad pada [readings] berada di koordinat
/// gambar TEGAK (portrait) berukuran [uprightSize].
abstract class FrameSource {
  Future<void> init();
  Stream<FrameReading> readings();
  Size get uprightSize;
  Widget preview();
  Future<String> takePicture();
  Future<void> setTorch(bool on);

  /// Aplikasi ke latar belakang: lepas kamera (permukaan layar bisa hilang → crash bila tetap dipakai).
  Future<void> pause();

  /// Aplikasi kembali: buka kamera lagi; [readings] tetap stream yang sama.
  Future<void> resume();
  Future<void> dispose();
}

class CameraFrameSource implements FrameSource {
  CameraController? _c;
  final _out = StreamController<FrameReading>.broadcast();
  StreamSubscription<UserAccelerometerEvent>? _accel;
  final _motionWindow = <(int, double)>[]; // (ms, magnitudo)
  final _clock = Stopwatch();
  bool _busy = false;
  int _sensor = 90;

  @override
  Future<void> init() async {
    await _open();
    _clock.start();
    _accel = userAccelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      final now = _clock.elapsedMilliseconds;
      _motionWindow.add((now, math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z)));
      _motionWindow.removeWhere((m) => now - m.$1 > 300);
    });
  }

  @override
  Future<void> pause() async {
    final c = _c;
    _c = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c.dispose();
  }

  @override
  Future<void> resume() async {
    if (_c == null && !_out.isClosed) await _open();
  }

  Future<void> _open() async {
    final cams = await availableCameras();
    final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
    _sensor = back.sensorOrientation;
    final c = CameraController(back, ResolutionPreset.max,
        enableAudio: false, imageFormatGroup: ImageFormatGroup.yuv420);
    _c = c;
    await c.initialize();
    await c.setFlashMode(FlashMode.off);
    await c.setFocusMode(FocusMode.auto);
    try {
      await c.setFocusPoint(const Offset(0.5, 0.5));
    } catch (_) {/* tidak semua perangkat mendukung titik fokus */}
    await c.startImageStream(_onImage);
  }

  double get _motion =>
      _motionWindow.isEmpty ? 0 : _motionWindow.map((m) => m.$2).reduce((a, b) => a + b) / _motionWindow.length;

  Future<void> _onImage(CameraImage im) async {
    if (_busy || _out.isClosed) return; // buang frame selama analisis sebelumnya berjalan
    _busy = true;
    try {
      final y = im.planes.first;
      final bytes = Uint8List.fromList(y.bytes);
      final w = im.width, h = im.height, stride = y.bytesPerRow;
      // bidang warna (U, V) membantu mengenali kertas di latar terang berwarna
      final uv = im.planes.length >= 3 ? (im.planes[1], im.planes[2]) : null;
      final res = await analyzeInIsolate(bytes, w, h, stride,
          u: uv == null ? null : Uint8List.fromList(uv.$1.bytes),
          v: uv == null ? null : Uint8List.fromList(uv.$2.bytes),
          uvRowStride: uv?.$1.bytesPerRow ?? 0,
          uvPixelStride: uv?.$1.bytesPerPixel ?? 1);
      if (_out.isClosed) return;
      _out.add(FrameReading(
        quad: res.quad == null ? null : _toUpright(res.quad!, w.toDouble(), h.toDouble()),
        sharpness: res.sharpness,
        motion: _motion,
        t: _clock.elapsed,
      ));
    } finally {
      _busy = false;
    }
  }

  Quad _toUpright(Quad q, double w, double h) => Quad.ordered(q.pts.map((p) {
        return switch (_sensor) {
          90 => Offset(h - p.dy, p.dx),
          270 => Offset(p.dy, w - p.dx),
          180 => Offset(w - p.dx, h - p.dy),
          _ => p,
        };
      }).toList());

  @override
  Size get uprightSize {
    final s = _c?.value.previewSize ?? const Size(1920, 1080);
    final long = math.max(s.width, s.height), short = math.min(s.width, s.height);
    return Size(short, long);
  }

  @override
  Stream<FrameReading> readings() => _out.stream;

  @override
  Widget preview() => _c == null ? const SizedBox() : CameraPreview(_c!);

  @override
  Future<String> takePicture() async {
    final c = _c;
    if (c == null) throw StateError('kamera sedang dilepas');
    return (await c.takePicture()).path;
  }

  @override
  Future<void> setTorch(bool on) async => _c?.setFlashMode(on ? FlashMode.torch : FlashMode.off);

  @override
  Future<void> dispose() async {
    await _accel?.cancel();
    await _out.close();
    final c = _c;
    _c = null;
    if (c != null) {
      if (c.value.isStreamingImages) await c.stopImageStream();
      await c.dispose();
    }
  }
}

/// Top-level agar closure isolate hanya membawa argumen (bukan `this`).
Future<FrameResult> analyzeInIsolate(Uint8List y, int w, int h, int stride,
        {Uint8List? u, Uint8List? v, int uvRowStride = 0, int uvPixelStride = 1}) =>
    Isolate.run(() => analyzeYuv(y, w, h, stride, u: u, v: v, uvRowStride: uvRowStride, uvPixelStride: uvPixelStride));

typedef PageProcessor = Future<String> Function({
  required String rawPath,
  required Quad? quad,
  required PageFilter filter,
  required String outDir,
});

/// Diproses di isolate terpisah agar UI tetap lancar.
Future<String> processInIsolate({
  required String rawPath,
  required Quad? quad,
  required PageFilter filter,
  required String outDir,
}) =>
    Isolate.run(() => processCapture(rawPath: rawPath, quad: quad, filter: filter, outDir: outDir));

final frameSourceProvider = Provider.autoDispose<FrameSource>((ref) {
  final s = CameraFrameSource();
  ref.onDispose(s.dispose);
  return s;
});

/// Jumlah foto per jepretan (jepret beruntun); yang tertajam disimpan.
final burstCountProvider = Provider<int>((_) => 3);

typedef BurstPicker = Future<String> Function(List<String> paths);

Future<String> pickSharpestInIsolate(List<String> paths) => Isolate.run(() => pickSharpest(paths));

final burstPickerProvider = Provider<BurstPicker>((_) => pickSharpestInIsolate);

final captureGateFactoryProvider = Provider<CaptureGate Function()>((_) => CaptureGate.new);

final pageProcessorProvider = Provider<PageProcessor>((_) => processInIsolate);

/// Folder sementara sesi (foto mentah + halaman). Di-override di main().
final sessionDirProvider = Provider<String>((_) => throw UnimplementedError('sessionDirProvider belum di-set'));

/// Mode Presisi: layar kamera dikunci landscape; layar lain tegak.
abstract class OrientationLock {
  Future<void> landscape();
  Future<void> portrait();
}

class SystemOrientationLock implements OrientationLock {
  @override
  Future<void> landscape() =>
      SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  @override
  Future<void> portrait() => SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
}

final orientationLockProvider = Provider<OrientationLock>((_) => SystemOrientationLock());

typedef Stitcher = Future<StitchResult> Function(List<String> paths, String outPath);

final stitcherProvider = Provider<Stitcher>((_) => stitchInIsolate);
