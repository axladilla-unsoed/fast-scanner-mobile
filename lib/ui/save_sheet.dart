import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:math' as math;
import 'dart:typed_data';

import '../domain/file_namer.dart';
import '../domain/paper_size.dart';
import '../domain/scan_session.dart';
import '../storage/document_saver.dart';
import '../export/page_bytes.dart';
import '../storage/document_store.dart';
import '../storage/settings_store.dart';
import '../theme/app_theme.dart';

/// Hasil simpan, untuk layar Selesai.
class SaveOutcome {
  const SaveOutcome({
    required this.path,
    required this.format,
    required this.paper,
    required this.pages,
    required this.bytes,
    required this.elapsed,
    this.dpi = 200,
  });
  final String path; // file pertama (PDF, atau JPG halaman 1)
  final ExportFormat format;
  final PaperSize? paper; // null untuk JPG
  final int pages;
  final int bytes;
  final Duration? elapsed; // jepretan pertama → tersimpan
  final int dpi;

  String get name => path.split('/').last;
}

class SaveSheet extends ConsumerStatefulWidget {
  const SaveSheet({super.key, required this.onSaved});
  final void Function(SaveOutcome) onSaved;

  @override
  ConsumerState<SaveSheet> createState() => _SaveSheetState();
}

class _SaveSheetState extends ConsumerState<SaveSheet> {
  ExportFormat _fmt = ExportFormat.pdf;
  PaperSize _paper = PaperSize.a4;
  late final TextEditingController _name = TextEditingController(text: baseName(DateTime.now()));
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Sisi panjang tiap halaman (dibaca dari header JPEG), di-cache per path.
  final _edges = <String, int?>{};
  int? _longEdge(String path) => _edges.putIfAbsent(path, () {
        try {
          final raf = File(path).openSync();
          final head = raf.readSync(65536);
          raf.closeSync();
          final s = jpegSize(Uint8List.fromList(head));
          return s == null ? null : math.max(s.w, s.h);
        } catch (_) {
          return null;
        }
      });

  PaperSize? get _paperOrNull => _fmt == ExportFormat.pdf ? _paper : null;

  int _estimateBytes(int dpi) {
    final target = targetLongEdge(_paperOrNull, dpi);
    var sum = 0.0;
    for (final p in ref.read(scanSessionProvider).pages) {
      try {
        final size = File(p.processedPath).lengthSync();
        final edge = _longEdge(p.processedPath);
        final f = edge == null || edge <= target ? 1.0 : math.pow(target / edge, 2).toDouble();
        sum += size * f;
      } catch (_) {}
    }
    return sum.round();
  }

  /// Halaman yang detail aslinya di bawah DPI pilihan → (jumlah, DPI asli terendah).
  (int, int) _lowDetail(int dpi) {
    var n = 0, minDpi = 1 << 30;
    for (final p in ref.read(scanSessionProvider).pages) {
      final edge = _longEdge(p.processedPath);
      if (edge == null) continue;
      final nd = nativeDpi(edge, _paperOrNull);
      if (nd < dpi - 5) {
        n++;
        minDpi = math.min(minDpi, nd);
      }
    }
    return (n, minDpi);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final session = ref.read(scanSessionProvider);
      final dir = await ref.read(documentStoreProvider).scansDir();
      final files = await saveDocument(
        pages: session.pages,
        format: _fmt,
        paper: _paper,
        base: _name.text,
        outDir: dir.path,
        dpi: ref.read(settingsProvider).dpi,
      );
      final bytes = files.fold<int>(0, (s, f) => s + f.lengthSync());
      final outcome = SaveOutcome(
        path: files.first.path,
        format: _fmt,
        paper: _fmt == ExportFormat.pdf ? _paper : null,
        pages: session.pages.length,
        bytes: bytes,
        elapsed: session.firstShotAt == null ? null : DateTime.now().difference(session.firstShotAt!),
        dpi: ref.read(settingsProvider).dpi,
      );
      deleteSessionFiles(session.pages);
      ref.read(scanSessionProvider.notifier).reset();
      ref.invalidate(documentListProvider);
      widget.onSaved(outcome);
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal menyimpan: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = ref.watch(scanSessionProvider).pages.length;
    final dpi = ref.watch(settingsProvider).dpi;
    final mm = _paperOrNull ?? PaperSize.a4;
    final pxW = (mm.widthPt / 72 * dpi).round(), pxH = (mm.heightPt / 72 * dpi).round();
    final (lowN, lowDpi) = _lowDetail(dpi);
    const label = TextStyle(fontSize: 12, color: AppColors.muted, letterSpacing: .8, fontWeight: FontWeight.w600);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('SIMPAN SEBAGAI', style: label),
        const SizedBox(height: 8),
        SegmentedButton<ExportFormat>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ExportFormat.pdf, label: Text('PDF')),
            ButtonSegment(value: ExportFormat.jpg, label: Text('Gambar (JPG)')),
          ],
          selected: {_fmt},
          onSelectionChanged: (s) => setState(() => _fmt = s.first),
        ),
        if (_fmt == ExportFormat.pdf) ...[
          const SizedBox(height: 14),
          Column(key: const Key('paperRow'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('UKURAN KERTAS', style: label),
            const SizedBox(height: 8),
            SegmentedButton<PaperSize>(
              showSelectedIcon: false,
              segments: [for (final p in PaperSize.values) ButtonSegment(value: p, label: Text(p.label))],
              selected: {_paper},
              onSelectionChanged: (s) => setState(() => _paper = s.first),
            ),
          ]),
        ],
        const SizedBox(height: 14),
        const Text('KUALITAS', style: label),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 2)),
          ),
          segments: [
            for (final d in kDpiChoices) ButtonSegment(value: d, label: _QLabel(_kQualityName[d]!, '$d')),
          ],
          selected: {dpi},
          onSelectionChanged: (s) => ref.read(settingsProvider.notifier).setDpi(s.first),
        ),
        const SizedBox(height: 6),
        Text('$pxW × $pxH px per halaman${_fmt == ExportFormat.pdf ? '' : ' (setara A4)'}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        if (lowN > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '⚠ Detail asli ±$lowDpi DPI pada $lowN dari $n halaman — disimpan apa adanya, tidak diperbesar. '
              'Untuk detail lebih, pakai mode Manual dan potret lebih dekat.',
              style: const TextStyle(fontSize: 12, color: Color(0xFFB45309), fontWeight: FontWeight.w600),
            ),
          ),
        const SizedBox(height: 14),
        const Text('NAMA FILE', style: label),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          decoration: InputDecoration(
            filled: true,
            fillColor: AppColors.surface2,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            suffixText: _fmt == ExportFormat.pdf ? '.pdf' : '_hal1.jpg',
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Text(
              _fmt == ExportFormat.pdf ? '$n halaman → 1 file PDF ${_paper.shortName}' : '$n file JPG',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
          Text('± ${formatBytes(_estimateBytes(dpi))}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        ]),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: AppColors.danger)),
        ],
        const SizedBox(height: 14),
        FilledButton(
          key: const Key('saveBtn'),
          onPressed: _saving || n == 0 ? null : _save,
          child: Text(_saving ? 'Menyimpan…' : 'Simpan'),
        ),
      ]),
    );
  }
}

const _kQualityName = {150: 'Hemat', 200: 'Standar', 300: 'Tinggi', 400: 'Sangat', 500: 'Maks'};

class _QLabel extends StatelessWidget {
  const _QLabel(this.title, this.sub);
  final String title, sub;
  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, maxLines: 1),
          Text('$sub DPI', maxLines: 1, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w400)),
        ]),
      );
}
