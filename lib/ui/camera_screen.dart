import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/quad.dart';
import '../domain/scan_page.dart';
import '../domain/scan_session.dart';
import '../scan/camera_pipeline.dart';
import '../scan/capture_gate.dart';
import '../storage/settings_store.dart';
import 'crop_screen.dart';
import '../theme/app_theme.dart';

class CameraScreen extends ConsumerStatefulWidget {
  const CameraScreen({super.key, required this.onDone, required this.onCancel});
  final VoidCallback onDone;
  final VoidCallback onCancel;

  @override
  ConsumerState<CameraScreen> createState() => _CameraScreenState();
}

const _calibrate = bool.fromEnvironment('CALIBRATE');

class _CameraScreenState extends ConsumerState<CameraScreen> {
  FrameReading? _last;
  int _n = 0;
  late final FrameSource _src;
  late final CaptureGate _gate;
  StreamSubscription<FrameReading>? _sub;
  GateState? _state;
  Quad? _quad;
  bool _ready = false;
  String? _error;
  bool _torch = false;
  bool _flash = false;
  String? _toast;
  Timer? _toastTimer, _ticker;
  final _pending = <Future<void>>[];

  @override
  void initState() {
    super.initState();
    _src = ref.read(frameSourceProvider);
    _gate = ref.read(captureGateFactoryProvider)()..setMode(ref.read(settingsProvider).mode);
    _start();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted && ref.read(scanSessionProvider).firstShotAt != null) setState(() {});
    });
  }

  Future<void> _start() async {
    try {
      await _src.init();
      _sub = _src.readings().listen(_onReading);
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Kamera tidak bisa dibuka: $e');
    }
  }

  void _onReading(FrameReading r) {
    final s = _gate.update(r);
    if (!mounted) return;
    setState(() {
      _state = s;
      _quad = r.quad;
      _last = r;
    });
    if (_calibrate && (++_n % 5 == 0)) {
      // ignore: avoid_print
      print('FASTSCAN_CAL S=${r.sharpness.toStringAsFixed(0)} M=${r.motion.toStringAsFixed(2)} '
          'Q=${r.quad != null} edge=${s.edge} focus=${s.focus} still=${s.still} fire=${s.fire}');
    }
    if (s.fire) _capture();
  }

  Future<void> _capture() async {
    setState(() => _flash = true);
    Future.delayed(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _flash = false);
    });
    final dir = ref.read(sessionDirProvider);
    final session = ref.read(scanSessionProvider.notifier);
    final filter = ref.read(scanSessionProvider).filter;
    final process = ref.read(pageProcessorProvider);
    final burst = ref.read(burstCountProvider);
    final pick = ref.read(burstPickerProvider);
    final manual = _gate.mode == CaptureMode.manual;
    final job = () async {
      final shots = <String>[for (var i = 0; i < burst; i++) await _src.takePicture()];
      _gate.didCapture();
      final raw = shots.length == 1 ? shots.first : await pick(shots);
      Directory(dir).createSync(recursive: true);
      final out = await process(rawPath: raw, quad: null, filter: filter, outDir: dir);
      final id = '${DateTime.now().microsecondsSinceEpoch}';
      session.add(ScanPage(id: id, rawPath: raw, processedPath: out, quad: null));
      if (manual && mounted) {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CropScreen(pageId: id, fresh: true)));
        _showToast('Halaman ${ref.read(scanSessionProvider).pages.length} tersimpan · siap halaman berikutnya');
      } else {
        _showToast('Halaman ${ref.read(scanSessionProvider).pages.length} tersimpan · sudah di-crop otomatis');
      }
    }();
    _pending.add(job);
    try {
      await job;
    } catch (e) {
      _showToast('Gagal menyimpan foto: $e');
    } finally {
      _pending.remove(job);
      if (mounted) setState(() {});
    }
  }

  void _showToast(String m) {
    if (!mounted) return;
    setState(() => _toast = m);
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  Future<void> _done() async {
    await Future.wait(List.of(_pending));
    widget.onDone();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _toastTimer?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  String _hintText(GateState? s) {
    if (s == null) return 'Menyiapkan kamera…';
    if (_gate.manualPending && !s.ready) return 'Menunggu tajam untuk jepret…';
    if (_gate.mode == CaptureMode.manual && s.hint == GateHint.focusing) return 'Dekatkan ke halaman · tekan shutter';
    return switch (s.hint) {
      GateHint.searching => 'Mencari tepi dokumen…',
      GateHint.focusing => 'Memfokuskan…',
      GateHint.shaky => 'Goyang — tahan HP diam',
      GateHint.ready => _gate.auto ? 'Tajam ✓ — menjepret…' : 'Tajam ✓ — tekan shutter',
      GateHint.lowLight => 'Kurang cahaya — nyalakan lampu ⚡',
      GateHint.noEdge => 'Taruh dokumen di alas yang lebih gelap',
      GateHint.nextPage => 'Tersimpan ✓ — ganti halaman berikutnya',
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(frameSourceProvider); // menjaga kamera tetap hidup selama layar terbuka
    final session = ref.watch(scanSessionProvider);
    final n = session.pages.length;
    final s = _state;
    final ok = s?.ready ?? false;
    final first = session.firstShotAt;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            if (_error != null)
              Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
              ))
            else if (_ready)
              ClipRect(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: _src.uprightSize.width,
                    height: _src.uprightSize.height,
                    child: Stack(fit: StackFit.expand, children: [
                      _src.preview(),
                      if (_gate.mode == CaptureMode.auto)
                        CustomPaint(
                          key: const Key('quad'),
                          painter: QuadPainter(quad: _quad, color: ok ? AppColors.ok : AppColors.warn),
                        )
                      else
                        CustomPaint(painter: _GuidePainter(ok ? AppColors.ok : Colors.white)),
                    ]),
                  ),
                ),
              ),
            if (_flash) const ColoredBox(color: Color(0xD9FFFFFF)),
            SafeArea(
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(children: [
                    _Pill(text: '✕ Batal', onTap: widget.onCancel),
                    const Spacer(),
                    if (first != null)
                      _Pill(
                          text: '⏱ ${(DateTime.now().difference(first).inMilliseconds / 1000).toStringAsFixed(1)} dtk',
                          dark: true),
                    const Spacer(),
                    _ModeSwitch(
                      mode: _gate.mode,
                      onChanged: (m) {
                        setState(() => _gate.setMode(m));
                        ref.read(settingsProvider.notifier).setMode(m);
                        _showToast(m == CaptureMode.manual
                            ? 'Mode Manual · tekan shutter, lalu atur tepi'
                            : 'Mode Otomatis · jepret sendiri saat tajam');
                      },
                    ),
                  ]),
                ),
                const SizedBox(height: 14),
                _Pill(
                  text: _hintText(s),
                  color: ok
                      ? AppColors.ok
                      : (s?.hint == GateHint.nextPage ? AppColors.accent : AppColors.warn),
                ),
                const SizedBox(height: 8),
                if (s != null) _Meter(state: s, showEdge: _gate.mode == CaptureMode.auto),
                if (_calibrate && _last != null)
                  _Pill(
                    dark: true,
                    text: 'S=${_last!.sharpness.toStringAsFixed(0)}  M=${_last!.motion.toStringAsFixed(2)}  '
                        'Q=${_last!.quad == null ? '-' : 'ok'}',
                  ),
                if (s?.hint == GateHint.lowLight || _torch) ...[
                  const SizedBox(height: 10),
                  _Pill(
                    key: const Key('torch'),
                    text: _torch ? '⚡ Lampu ON' : '⚡ Nyalakan lampu',
                    on: _torch,
                    onTap: () async {
                      setState(() => _torch = !_torch);
                      await _src.setTorch(_torch);
                    },
                  ),
                ],
              ]),
            ),
            if (_toast != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Center(child: _Pill(text: _toast!, dark: true)),
              ),
          ]),
        ),
        Container(
          height: 140,
          color: AppColors.surface,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(children: [
            SizedBox(width: 92, child: Align(alignment: Alignment.centerLeft, child: _Stack(count: n))),
            const Spacer(),
            GestureDetector(
              key: const Key('shutter'),
              onTap: () {
                _gate.requestManual();
                if (!ok) _showToast('Shutter ditekan · menjepret begitu gambar tajam');
                setState(() {});
              },
              child: Container(
                width: 78,
                height: 78,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.accent, width: 4)),
                child: const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.accent)),
              ),
            ),
            const Spacer(),
            SizedBox(
              width: 92,
              child: FilledButton(
                key: const Key('done'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 46), padding: EdgeInsets.zero),
                onPressed: n == 0 ? null : _done,
                child: Text(n == 0 ? 'Selesai' : 'Selesai ($n)'),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Menggambar tepi dokumen: kuning = memfokuskan, hijau = siap/tajam.
class QuadPainter extends CustomPainter {
  QuadPainter({required this.quad, required this.color});
  final Quad? quad;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final q = quad;
    if (q == null) return;
    final path = Path()..addPolygon(q.pts, true);
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.shortestSide / 120);
    for (final p in q.pts) {
      canvas.drawCircle(p, size.shortestSide / 70, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(QuadPainter old) => old.quad != quad || old.color != color;
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.text, this.onTap, this.on = false, this.dark = false, this.color});
  final String text;
  final VoidCallback? onTap;
  final bool on, dark;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final bg = on ? AppColors.accent : (dark ? const Color(0xE6132033) : const Color(0xF0FFFFFF));
    final fg = on || dark ? Colors.white : (color ?? AppColors.text);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({required this.state, this.showEdge = true});
  final GateState state;
  final bool showEdge;

  @override
  Widget build(BuildContext context) {
    Widget chk(bool on, String label) => Text('${on ? '✓' : '○'} $label',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: on ? AppColors.ok : AppColors.muted));
    final good = state.sharpness01 >= 0.7;
    return Container(
      width: 240,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(color: const Color(0xF0FFFFFF), borderRadius: BorderRadius.circular(12)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 14, children: [
            if (showEdge) chk(state.edge, 'Tepi'),
            chk(state.focus, 'Fokus'),
            chk(state.still, 'Diam'),
          ]),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(builder: (_, c) {
          return SizedBox(
            height: 10,
            child: Stack(children: [
              Positioned.fill(
                top: 2,
                bottom: 2,
                child: DecoratedBox(
                    decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(3))),
              ),
              Positioned(
                left: 0,
                top: 2,
                bottom: 2,
                width: c.maxWidth * (state.edge ? state.sharpness01 : 0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: good ? AppColors.ok : AppColors.warn, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              Positioned(left: c.maxWidth * 0.7, top: 0, bottom: 0, width: 2, child: const ColoredBox(color: AppColors.text)),
            ]),
          );
        }),
      ]),
    );
  }
}

class _Stack extends StatelessWidget {
  const _Stack({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox(width: 58, height: 58);
    return SizedBox(
      width: 62,
      height: 62,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.surface2,
            border: Border.all(color: AppColors.line, width: 2),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.description_outlined, color: AppColors.accent),
        ),
        Positioned(
          right: -6,
          top: -6,
          child: CircleAvatar(
            radius: 12,
            backgroundColor: AppColors.accent,
            child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
        ),
      ]),
    );
  }
}

/// Pilihan mode kamera: Otomatis | Manual.
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.mode, required this.onChanged});
  final CaptureMode mode;
  final ValueChanged<CaptureMode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(CaptureMode m, String label) {
      final on = m == mode;
      return GestureDetector(
        onTap: () => onChanged(m),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(color: on ? AppColors.accent : Colors.transparent, borderRadius: BorderRadius.circular(999)),
          child: Text(label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Colors.white : AppColors.muted)),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: const Color(0xEBFFFFFF), borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg(CaptureMode.auto, 'Otomatis'),
        seg(CaptureMode.manual, 'Manual'),
      ]),
    );
  }
}

/// Mode Manual: bingkai panduan putus-putus (tepi tidak dideteksi).
class _GuidePainter extends CustomPainter {
  _GuidePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Rect.fromLTRB(size.width * 0.08, size.height * 0.10, size.width * 0.92, size.height * 0.94),
      Radius.circular(size.shortestSide / 40),
    );
    final paint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide / 200;
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      final dash = size.shortestSide / 30;
      for (var d = 0.0; d < m.length; d += dash * 2) {
        canvas.drawPath(m.extractPath(d, d + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.color != color;
}
