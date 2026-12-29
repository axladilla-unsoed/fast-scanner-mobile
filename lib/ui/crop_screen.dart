import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/quad.dart';
import '../domain/scan_session.dart';
import '../scan/camera_pipeline.dart';
import '../scan/image_processor.dart';
import '../theme/app_theme.dart';

class PhotoInfo {
  const PhotoInfo(this.size, this.detected);
  final Size size;
  final Quad? detected;
}

Future<PhotoInfo> _inspect(String path) async {
  final (w, h, q) = await Isolate.run(() => inspectPhoto(path));
  return PhotoInfo(Size(w.toDouble(), h.toDouble()), q);
}

final photoInfoProvider = FutureProvider.autoDispose.family<PhotoInfo, String>((ref, path) => _inspect(path));

/// Mengatur 4 sudut tepi dokumen secara manual di atas foto mentah.
class CropScreen extends ConsumerStatefulWidget {
  const CropScreen({super.key, required this.pageId, this.fresh = false});
  final String pageId;

  /// true = baru dijepret di mode Manual: judul "Atur tepi halaman N",
  /// sudut awal kotak di dalam pinggir foto bila tepi tidak terdeteksi.
  final bool fresh;

  @override
  ConsumerState<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends ConsumerState<CropScreen> {
  List<Offset>? _pts; // koordinat foto
  bool _saving = false;

  List<Offset> _initial(PhotoInfo info, Quad? existing) {
    final q = existing ?? info.detected;
    if (q != null) return List.of(q.pts);
    final w = info.size.width, h = info.size.height;
    final mx = widget.fresh ? w * 0.06 : 0.0, my = widget.fresh ? h * 0.05 : 0.0;
    return [Offset(mx, my), Offset(w - mx, my), Offset(w - mx, h - my), Offset(mx, h - my)];
  }

  Future<void> _save(String rawPath) async {
    final page = ref.read(scanSessionProvider).pages.firstWhere((p) => p.id == widget.pageId);
    final q = Quad.ordered(_pts!);
    setState(() => _saving = true);
    final dir = ref.read(sessionDirProvider);
    try {
      Directory(dir).createSync(recursive: true);
    } catch (_) {}
    final out = await ref.read(pageProcessorProvider)(
      rawPath: rawPath,
      quad: q,
      filter: ref.read(scanSessionProvider).filter,
      outDir: dir,
    );
    ref.read(scanSessionProvider.notifier).replace(page.copyWith(quad: q, processedPath: out));
    if (page.processedPath != out && page.processedPath != page.rawPath) {
      try {
        File(page.processedPath).deleteSync(); // halaman lama tidak dipakai lagi
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(scanSessionProvider).pages.where((p) => p.id == widget.pageId).firstOrNull;
    if (page == null) return const Scaffold(body: Center(child: Text('Halaman tidak ditemukan')));
    final info = ref.watch(photoInfoProvider(page.rawPath));
    final pages = ref.watch(scanSessionProvider).pages;
    final no = pages.indexWhere((p) => p.id == widget.pageId) + 1;
    return Scaffold(
      appBar: AppBar(title: Text(widget.fresh ? 'Atur tepi halaman $no' : 'Sesuaikan tepi')),
      body: info.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Foto tidak bisa dibuka: $e')),
        data: (pi) {
          _pts ??= _initial(pi, page.quad);
          return Column(children: [
            if (widget.fresh)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                    page.stitched
                        ? '🧪 Hasil jahitan · pastikan 4 sudut di tepi halaman'
                        : 'Geser titik di sisi lipatan ke batas halaman',
                    style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              ),
            Expanded(
              child: Container(
                color: AppColors.surface2,
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: pi.size.width / pi.size.height,
                    child: LayoutBuilder(builder: (context, c) {
                      final s = c.maxWidth / pi.size.width; // foto → layar
                      final shown = _pts!.map((p) => p * s).toList();
                      return Stack(clipBehavior: Clip.none, children: [
                        Positioned.fill(
                          child: Image.file(File(page.rawPath), fit: BoxFit.fill,
                              errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFDDE3EA))),
                        ),
                        Positioned.fill(child: CustomPaint(painter: _CropPainter(shown))),
                        for (var i = 0; i < 4; i++)
                          Positioned(
                            left: shown[i].dx - 22,
                            top: shown[i].dy - 22,
                            child: GestureDetector(
                              key: Key('handle_$i'),
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: (d) => setState(() {
                                final p = _pts![i] + d.delta / s;
                                _pts![i] = Offset(p.dx.clamp(0, pi.size.width), p.dy.clamp(0, pi.size.height));
                              }),
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: Center(
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      color: AppColors.accent,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white, width: 3),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ]);
                    }),
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Row(children: [
                  Expanded(
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: () => setState(() => _pts = _initial(pi, null)),
                      child: const Text('Auto lagi'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : () => _save(page.rawPath),
                      child: Text(_saving ? 'Memproses…' : (widget.fresh ? 'Simpan · lanjut' : 'Simpan tepi')),
                    ),
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.pts);
  final List<Offset> pts;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addPolygon(pts, true);
    canvas.drawPath(path, Paint()..color = AppColors.accent.withValues(alpha: 0.12));
    canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);
  }

  @override
  bool shouldRepaint(_CropPainter old) => true;
}
