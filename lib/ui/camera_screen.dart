import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/presisi_pieces.dart';
import '../domain/quad.dart';
import '../domain/scan_page.dart';
import '../domain/scan_session.dart';
import '../scan/camera_pipeline.dart';
import '../scan/capture_gate.dart';
import '../scan/stitcher.dart';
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

class _CameraScreenState extends ConsumerState<CameraScreen> with WidgetsBindingObserver {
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

  // Mode Presisi
  late final OrientationLock _orient;
  final _pieces = PresisiPieces();
  bool _info = false; // lembar penjelasan
  int _stitchingN = 0; // >0 = sedang menjahit
  StitchFail? _fail;
  int _retakeSel = 0; // potongan yang dipilih di layar gagal
  int? _retakeIdx; // sedang mengganti potongan ini (jepretan berikut menggantikannya)
  bool _detail = false;
  bool _camPaused = false;
  bool get _presisi => _gate.mode == CaptureMode.presisi;

  @override
  void initState() {
    super.initState();
    _src = ref.read(frameSourceProvider);
    _gate = ref.read(captureGateFactoryProvider)()..setMode(ref.read(settingsProvider).mode);
    _orient = ref.read(orientationLockProvider);
    WidgetsBinding.instance.addObserver(this);
    if (_presisi) {
      _orient.landscape();
      _info = !ref.read(settingsProvider).presisiInfoSeen;
    }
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

  /// Aplikasi ke latar belakang → lepas kamera; kembali → buka lagi (tanpa ini engine bisa
  /// menggambar ke permukaan yang sudah hilang → crash saat kembali ke aplikasi).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive || AppLifecycleState.hidden || AppLifecycleState.paused:
        if (_camPaused || !_ready) return;
        _camPaused = true;
        setState(() {});
        _src.pause();
      case AppLifecycleState.resumed:
        if (!_camPaused) return;
        _src.resume().then((_) {
          if (!mounted) return;
          setState(() => _camPaused = false);
          if (_presisi) _orient.landscape();
        }, onError: (Object e) {
          if (mounted) setState(() => _error = 'Kamera tidak bisa dibuka lagi. Tutup lalu buka FastScan.');
        });
      case AppLifecycleState.detached:
        break;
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
    final presisi = _presisi;
    final job = () async {
      final shots = <String>[for (var i = 0; i < burst; i++) await _src.takePicture()];
      _gate.didCapture();
      final raw = shots.length == 1 ? shots.first : await pick(shots);
      if (presisi && _retakeIdx != null) {
        final i = _retakeIdx!;
        _pieces.replaceAt(i, raw);
        setState(() => _retakeIdx = null);
        _showToast('Potongan ${i + 1} diganti · menjahit ulang…');
        unawaited(_stitch());
        return;
      }
      if (presisi) {
        _pieces.add(raw);
        _showToast('Potongan ${_pieces.count} tersimpan · '
            '${_pieces.canStitch ? 'lanjut atau tekan Jahit' : 'geser ke bagian berikutnya'}');
        return;
      }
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

  void _setMode(CaptureMode m) {
    if (m == _gate.mode) return;
    final wasPresisi = _presisi;
    setState(() => _gate.setMode(m));
    ref.read(settingsProvider.notifier).setMode(m);
    if (wasPresisi) {
      final dropped = _pieces.count;
      _pieces.discardAll();
      _fail = null;
      _info = false;
      _orient.portrait();
      if (dropped > 0) return _showToast('Potongan belum dijahit dibuang');
    }
    if (m == CaptureMode.presisi) {
      _orient.landscape();
      setState(() => _info = !ref.read(settingsProvider).presisiInfoSeen);
      return _showToast('Mode Presisi 🧪 · potret potongan dari atas, tekan Jahit bila selesai');
    }
    _showToast(m == CaptureMode.manual
        ? 'Mode Manual · tekan shutter, lalu atur tepi'
        : 'Mode Otomatis · jepret sendiri saat tajam');
  }

  /// Jahit potongan → halaman baru (stitched) → Atur tepi (tegak) → kembali landscape.
  Future<void> _stitch() async {
    if (_stitchingN > 0 || !_pieces.canStitch) return;
    final n = _pieces.count;
    setState(() {
      _stitchingN = n;
      _fail = null;
    });
    final dir = ref.read(sessionDirProvider);
    final out = '$dir/stitch_${DateTime.now().microsecondsSinceEpoch}.jpg';
    final sw = Stopwatch()..start();
    StitchResult r;
    try {
      try {
        Directory(dir).createSync(recursive: true);
      } catch (_) {}
      r = await ref.read(stitcherProvider)(_pieces.paths, out);
    } catch (e) {
      final mem = e is OutOfMemoryError || '$e'.toLowerCase().contains('memory');
      r = StitchFail(1, n, 0, '$e', kind: mem ? StitchFailKind.memory : StitchFailKind.unknown);
    }
    // ignore: avoid_print
    print('FASTSCAN_STITCH ms=${sw.elapsedMilliseconds} n=$n ${r is StitchOk ? 'ok inliers=${r.inliers}' : 'fail'}'
        '${r is StitchFail ? ' pair=${r.pairA}-${r.pairB} kind=${r.kind.name} reason="${r.reason}"' : ''}');
    if (!mounted) return;
    if (r is StitchFail) {
      final fail = r;
      return setState(() {
        _stitchingN = 0;
        _fail = fail;
        _detail = false;
        _retakeSel = (fail.pairB - 1).clamp(0, _pieces.count - 1);
      });
    }
    final ok = r as StitchOk;
    _pieces.discardAll();
    final processed = await ref.read(pageProcessorProvider)(
        rawPath: ok.path, quad: null, filter: ref.read(scanSessionProvider).filter, outDir: dir);
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    ref
        .read(scanSessionProvider.notifier)
        .add(ScanPage(id: id, rawPath: ok.path, processedPath: processed, quad: null, stitched: true));
    if (!mounted) return;
    setState(() => _stitchingN = 0);
    await _orient.portrait();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CropScreen(pageId: id, fresh: true)));
    if (!mounted) return;
    if (_presisi) await _orient.landscape();
    _showToast('Halaman ${ref.read(scanSessionProvider).pages.length} tersimpan · siap halaman berikutnya');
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

  /// Pesan gagal jahit dalam bahasa awam + deretan potongan (yang bermasalah ditandai).
  Widget _failSheet(StitchFail f) {
    final pair = f.kind == StitchFailKind.overlap || f.kind == StitchFailKind.shape;
    final (title, body) = switch (f.kind) {
      StitchFailKind.overlap => (
          'Potongan belum bisa disambung',
          'Potongan ${f.pairB} tidak nyambung dengan potongan ${f.pairA} — bagian yang sama kurang banyak '
              'terlihat di keduanya.'
        ),
      StitchFailKind.shape => (
          'Potongan belum bisa disambung',
          'Potongan ${f.pairB} terlihat miring atau terlalu jauh dibanding potongan ${f.pairA}.'
        ),
      StitchFailKind.memory => ('HP kehabisan memori', 'HP kehabisan memori untuk menjahit sebanyak ini.'),
      StitchFailKind.unreadable => (
          'Foto potongan tidak terbaca',
          'Foto potongan ${f.pairB} tidak bisa dibaca. Potret ulang potongan itu.'
        ),
      StitchFailKind.unknown => ('Terjadi kesalahan tak terduga saat menjahit', 'Potongan Anda masih tersimpan.'),
    };
    final canRetake = pair || f.kind == StitchFailKind.unreadable;
    return _Sheet(
      title: title,
      body: body,
      note: canRetake
          ? 'Ketuk potongan yang ingin diulang (biasanya ${f.pairB}). Potret lagi dengan tumpang tindih ±⅓.'
          : null,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (canRetake)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
              for (var i = 0; i < _pieces.count; i++) ...[
                _PieceThumb(
                  key: Key('pieceThumb_$i'),
                  index: i,
                  path: _pieces.paths[i],
                  bad: pair ? (i + 1 == f.pairA || i + 1 == f.pairB) : i + 1 == f.pairB,
                  selected: i == _retakeSel,
                  onTap: () => setState(() => _retakeSel = i),
                ),
                if (i < _pieces.count - 1)
                  Text(pair && i + 1 == f.pairA ? '✕' : '✓',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: pair && i + 1 == f.pairA ? AppColors.danger : AppColors.ok)),
              ],
            ]),
          ),
        if (_detail)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Detail: sambungan ${f.pairA}–${f.pairB}, ${f.reason}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
      ]),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _pieces.discardAll();
            _fail = null;
          }),
          child: const Text('Batalkan halaman'),
        ),
        if (!_detail) TextButton(onPressed: () => setState(() => _detail = true), child: const Text('Detail')),
        if (canRetake)
          FilledButton(
            onPressed: () => setState(() {
              _retakeIdx = _retakeSel;
              _fail = null;
            }),
            child: Text('Ulangi potongan ${_retakeSel + 1}'),
          )
        else
          FilledButton(
            onPressed: () {
              setState(() => _fail = null);
              _stitch();
            },
            child: const Text('Coba lagi'),
          ),
      ],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pieces.discardAll();
    if (_presisi) _orient.portrait();
    _sub?.cancel();
    _toastTimer?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  String _hintText(GateState? s) {
    if (s == null) return 'Menyiapkan kamera…';
    if (_gate.manualPending && !s.ready) return 'Menunggu tajam untuk jepret…';
    if (_retakeIdx != null) {
      return 'Mengganti potongan ${_retakeIdx! + 1} dari ${_pieces.count}'
          '${_retakeIdx! > 0 ? ' · sejajarkan dengan jejak potongan $_retakeIdx' : ' · bagian paling atas'}';
    }
    if (_presisi && s.hint == GateHint.focusing) {
      return _pieces.count == 0
          ? 'Potongan 1 · bagian atas halaman'
          : 'Potongan ${_pieces.count + 1} · geser ke bawah, sejajarkan jejak';
    }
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
    final land = _presisi;
    final up = _src.uprightSize;
    final pv = land ? Size(up.height, up.width) : up; // pratinjau mendatar saat landscape
    final jahit = _presisi && _pieces.count > 0;
    final busy = _stitchingN > 0 || _fail != null || _camPaused;
    final ghostIdx = _retakeIdx == null ? _pieces.count - 1 : _retakeIdx! - 1;

    final viewer = Stack(fit: StackFit.expand, children: [
            if (_error != null)
              Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
              ))
            else if (_ready && !_camPaused)
              ClipRect(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: pv.width,
                    height: pv.height,
                    child: Stack(fit: StackFit.expand, children: [
                      _src.preview(),
                      if (_gate.mode == CaptureMode.auto)
                        CustomPaint(
                          key: const Key('quad'),
                          painter: QuadPainter(quad: _quad, color: ok ? AppColors.ok : AppColors.warn),
                        )
                      else
                        CustomPaint(painter: _GuidePainter(ok ? AppColors.ok : (_presisi ? _kPurpleSoft : Colors.white))),
                    ]),
                  ),
                ),
              ),
            if (_presisi && ghostIdx >= 0) _Ghost(key: const Key('ghost'), path: _pieces.paths[ghostIdx]),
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
                    Flexible(
                      flex: 6,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: _ModeSwitch(mode: _gate.mode, onChanged: _setMode),
                      ),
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
            if (_presisi) Positioned(left: 12, bottom: 12, child: _PiecesBar(count: _pieces.count)),
            if (_toast != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: _presisi ? 64 : 16,
                child: Center(child: _Pill(text: _toast!, dark: true)),
              ),
          ]);

    final controls = Container(
          height: land ? null : 140,
          width: land ? 128 : null,
          color: AppColors.surface,
          padding: land ? const EdgeInsets.symmetric(vertical: 18) : const EdgeInsets.symmetric(horizontal: 22),
          child: Flex(direction: land ? Axis.vertical : Axis.horizontal, children: [
            SizedBox(
                width: 92,
                child: Align(alignment: land ? Alignment.center : Alignment.centerLeft, child: _Stack(count: n))),
            const Spacer(),
            GestureDetector(
              key: const Key('shutter'),
              onTap: () {
                if (busy || _info) return;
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
                style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 46), padding: EdgeInsets.zero, backgroundColor: jahit ? _kPurple : null),
                onPressed: jahit
                    ? (_pieces.canStitch && !busy && _retakeIdx == null ? _stitch : null)
                    : (n == 0 || busy ? null : _done),
                child: Text(_retakeIdx != null
                    ? 'Ganti ${_retakeIdx! + 1}…'
                    : jahit
                        ? 'Jahit (${_pieces.count})'
                        : (n == 0 ? 'Selesai' : 'Selesai ($n)')),
              ),
            ),
          ]),
        );
    // landscape: bilah navigasi / cutout bisa di kanan → panel tidak boleh terpotong
    final safeControls = land ? SafeArea(left: false, child: controls) : SafeArea(top: false, child: controls);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: land
              ? Row(children: [Expanded(child: viewer), ColoredBox(color: AppColors.surface, child: safeControls)])
              : Column(children: [Expanded(child: viewer), ColoredBox(color: AppColors.surface, child: safeControls)]),
        ),
        if (_info)
          _Sheet(
            key: const Key('presisiInfo'),
            title: '🧪 Mode Presisi (eksperimen)',
            body: 'Satu halaman dipotret beberapa potongan dari dekat (minimal 2, sebanyak yang Anda perlukan) '
                'lalu dijahit → detail ±400 DPI dengan 3 potongan (biasa ±257).\n'
                '• Pegang HP mendatar di atas halaman, mulai dari bagian atas.\n'
                '• Tiap potongan tumpang tindih ±⅓ dengan sebelumnya (ikuti jejak ungu).\n'
                '• Tekan Jahit bila semua bagian sudah terpotret.\n'
                '• ±3× lebih lambat dan kadang gagal menjahit — aplikasi meminta ulang, bukan menyimpan hasil jelek.',
            actions: [
              FilledButton(
                onPressed: () {
                  ref.read(settingsProvider.notifier).markPresisiInfoSeen();
                  setState(() => _info = false);
                },
                child: const Text('Mengerti'),
              ),
            ],
          ),
        if (_stitchingN > 0)
          _Sheet(
            title: 'Menjahit $_stitchingN potongan…',
            body: 'Mencocokkan titik, meluruskan, dan mencari sambungan di ruang kosong.',
            progress: true,
          ),
        if (_fail != null) _failSheet(_fail!),
      ]),
    );
  }
}

class _PieceThumb extends StatelessWidget {
  const _PieceThumb(
      {super.key, required this.index, required this.path, required this.bad, required this.selected, required this.onTap});
  final int index;
  final String path;
  final bool bad, selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 60,
          height: 44,
          decoration: BoxDecoration(
            color: bad ? const Color(0xFFFFF1F1) : Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
                color: selected ? _kPurple : (bad ? AppColors.danger : AppColors.line), width: selected ? 3 : 2),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(fit: StackFit.expand, children: [
            Image.file(File(path), fit: BoxFit.cover, cacheWidth: 160, errorBuilder: (_, _, _) => const SizedBox()),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(color: const Color(0xDDFFFFFF), borderRadius: BorderRadius.circular(5)),
                child: Text('${index + 1}', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.text)),
              ),
            ),
          ]),
        ),
      );
}

const _kPurple = Color(0xFF7C3AED);
const _kPurpleSoft = Color(0xFFA78BFA);

/// Sepertiga bawah potongan sebelumnya, samar di sepertiga atas pratinjau → panduan tumpang tindih.
class _Ghost extends StatelessWidget {
  const _Ghost({super.key, required this.path});
  final String path;

  @override
  Widget build(BuildContext context) => Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: IgnorePointer(
          child: LayoutBuilder(
            builder: (_, c) => Stack(children: [
              Opacity(
                opacity: 0.35,
                child: ClipRect(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: 1 / 3,
                    child: Image.file(File(path),
                        width: c.maxWidth,
                        fit: BoxFit.fitWidth,
                        cacheWidth: 1200,
                        errorBuilder: (_, _, _) => SizedBox(width: c.maxWidth, height: 360)),
                  ),
                ),
              ),
              Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 3, color: _kPurpleSoft)),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 8,
                child: Center(child: _Pill(text: 'Tepi bawah potongan sebelumnya — sejajarkan di sini', color: _kPurple)),
              ),
            ]),
          ),
        ),
      );
}

class _PiecesBar extends StatelessWidget {
  const _PiecesBar({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final slots = (count + 1).clamp(3, 6); // kotak terakhir = potongan berikutnya
    return Container(
      key: const Key('pieces'),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(color: const Color(0xF0FFFFFF), borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
        Text(count > 5 ? 'Potongan $count' : 'Potongan',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text)),
        for (var i = 0; i < slots; i++)
          Container(
            width: 18,
            height: 24,
            decoration: BoxDecoration(
              color: i < count ? const Color(0xFFEDE9FE) : AppColors.surface2,
              border: Border.all(color: i < count ? _kPurple : AppColors.line, width: 2),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ]),
    );
  }
}

/// Lembar di tengah layar (penjelasan / menjahit / gagal).
class _Sheet extends StatelessWidget {
  const _Sheet(
      {super.key,
      required this.title,
      required this.body,
      this.note,
      this.actions = const [],
      this.progress = false,
      this.child});
  final String title, body;
  final String? note;
  final List<Widget> actions;
  final Widget? child;
  final bool progress;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: ColoredBox(
          color: const Color(0x99132033),
          child: Center(
            child: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 460),
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (progress) ...[
                    const Center(child: CircularProgressIndicator(color: _kPurple)),
                    const SizedBox(height: 14),
                  ],
                  Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.text)),
                  const SizedBox(height: 8),
                  Text(body, style: const TextStyle(fontSize: 13, height: 1.5, color: AppColors.text)),
                  if (note != null) ...[
                    const SizedBox(height: 6),
                    Text(note!, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  ],
                  ?child,
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.end, children: actions),
                  ],
                ]),
              ),
            ),
          ),
        ),
      );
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

/// Pilihan mode kamera: Otomatis | Manual | Presisi (EKSP).
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.mode, required this.onChanged});
  final CaptureMode mode;
  final ValueChanged<CaptureMode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(CaptureMode m, String label, {bool exp = false}) {
      final on = m == mode;
      return GestureDetector(
        onTap: () => onChanged(m),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(color: on ? AppColors.accent : Colors.transparent, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Colors.white : AppColors.muted)),
            if (exp)
              Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(color: on ? Colors.white : _kPurple, borderRadius: BorderRadius.circular(6)),
                child: Text('EKSP',
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: on ? _kPurple : Colors.white)),
              ),
          ]),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: const Color(0xEBFFFFFF), borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg(CaptureMode.auto, 'Otomatis'),
        seg(CaptureMode.manual, 'Manual'),
        seg(CaptureMode.presisi, 'Presisi', exp: true),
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
