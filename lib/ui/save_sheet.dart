import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/file_namer.dart';
import '../domain/paper_size.dart';
import '../domain/scan_session.dart';
import '../storage/document_saver.dart';
import '../storage/document_store.dart';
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
  });
  final String path; // file pertama (PDF, atau JPG halaman 1)
  final ExportFormat format;
  final PaperSize? paper; // null untuk JPG
  final int pages;
  final int bytes;
  final Duration? elapsed; // jepretan pertama → tersimpan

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

  int _estimateBytes() {
    var sum = 0;
    for (final p in ref.read(scanSessionProvider).pages) {
      try {
        sum += File(p.processedPath).lengthSync();
      } catch (_) {}
    }
    return sum;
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
      );
      final bytes = files.fold<int>(0, (s, f) => s + f.lengthSync());
      final outcome = SaveOutcome(
        path: files.first.path,
        format: _fmt,
        paper: _fmt == ExportFormat.pdf ? _paper : null,
        pages: session.pages.length,
        bytes: bytes,
        elapsed: session.firstShotAt == null ? null : DateTime.now().difference(session.firstShotAt!),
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
          Text('± ${formatBytes(_estimateBytes())}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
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
