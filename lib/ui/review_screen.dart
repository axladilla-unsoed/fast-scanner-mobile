import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/scan_page.dart';
import '../domain/scan_session.dart';
import '../scan/camera_pipeline.dart';
import '../theme/app_theme.dart';
import 'crop_screen.dart';
import 'save_sheet.dart';

export 'save_sheet.dart' show SaveOutcome;

class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key, required this.onAddMore, required this.onSaved});
  final VoidCallback onAddMore;
  final void Function(SaveOutcome) onSaved;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  bool _busy = false;

  Future<void> _setFilter(PageFilter f) async {
    final notifier = ref.read(scanSessionProvider.notifier);
    if (ref.read(scanSessionProvider).filter == f) return;
    notifier.setFilter(f);
    setState(() => _busy = true);
    final process = ref.read(pageProcessorProvider);
    final dir = ref.read(sessionDirProvider);
    Directory(dir).createSync(recursive: true);
    try {
      for (final p in ref.read(scanSessionProvider).pages) {
        final out = await process(rawPath: p.rawPath, quad: p.quad, filter: f, outDir: dir);
        if (p.processedPath != p.rawPath && p.processedPath != out) {
          try {
            File(p.processedPath).deleteSync();
          } catch (_) {}
        }
        notifier.replace(p.copyWith(processedPath: out));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openSave() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SaveSheet(onSaved: (o) {
        Navigator.of(ctx).pop();
        widget.onSaved(o);
      }),
    );
  }

  void _openCrop(ScanPage p) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CropScreen(pageId: p.id)));
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(scanSessionProvider);
    final pages = session.pages;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), tooltip: 'Kembali ke kamera', onPressed: widget.onAddMore),
        title: Text('${pages.length} halaman'),
      ),
      body: Column(children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.58,
            ),
            itemCount: pages.length + 1,
            itemBuilder: (_, i) {
              if (i == pages.length) {
                return OutlinedButton(
                  onPressed: widget.onAddMore,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.line, width: 2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    foregroundColor: AppColors.muted,
                  ),
                  child: const Text('＋ Tambah halaman'),
                );
              }
              return _DraggablePage(
                index: i,
                page: pages[i],
                onMove: (from) => ref.read(scanSessionProvider.notifier).reorder(from, i),
                onRotate: () => ref.read(scanSessionProvider.notifier).rotate(pages[i].id),
                onDelete: () => ref.read(scanSessionProvider.notifier).remove(pages[i].id),
                onCrop: () => _openCrop(pages[i]),
              );
            },
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            boxShadow: [BoxShadow(color: Color(0x14142850), blurRadius: 16, offset: Offset(0, -4))],
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('FILTER (SEMUA HALAMAN)',
                  style: TextStyle(fontSize: 12, color: AppColors.muted, letterSpacing: .8, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SegmentedButton<PageFilter>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: PageFilter.original, label: Text('Asli')),
                  ButtonSegment(value: PageFilter.grayscale, label: Text('Grayscale')),
                  ButtonSegment(value: PageFilter.document, label: Text('Dokumen')),
                ],
                selected: {session.filter},
                onSelectionChanged: _busy ? null : (s) => _setFilter(s.first),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: pages.isEmpty || _busy ? null : _openSave,
                child: const Text('Lanjut simpan →'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _DraggablePage extends StatelessWidget {
  const _DraggablePage({
    required this.index,
    required this.page,
    required this.onMove,
    required this.onRotate,
    required this.onDelete,
    required this.onCrop,
  });
  final int index;
  final ScanPage page;
  final void Function(int from) onMove;
  final VoidCallback onRotate, onDelete, onCrop;

  @override
  Widget build(BuildContext context) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => d.data != index,
      onAcceptWithDetails: (d) => onMove(d.data),
      builder: (context, candidates, _) {
        final card = _PageCard(
          key: Key('card_${page.id}'),
          number: index + 1,
          page: page,
          highlight: candidates.isNotEmpty,
          onRotate: onRotate,
          onDelete: onDelete,
          onCrop: onCrop,
        );
        return LayoutBuilder(
          builder: (context, c) => LongPressDraggable<int>(
            data: index,
            delay: const Duration(milliseconds: 300),
            feedback: SizedBox(
              width: c.maxWidth,
              height: c.maxHeight,
              child: Material(
                color: Colors.transparent,
                elevation: 10,
                child: Transform.scale(scale: 1.05, child: _PageCard(number: index + 1, page: page)),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: card),
            child: card,
          ),
        );
      },
    );
  }
}

class _PageCard extends StatelessWidget {
  const _PageCard({
    super.key,
    required this.number,
    required this.page,
    this.highlight = false,
    this.onRotate,
    this.onDelete,
    this.onCrop,
  });
  final int number;
  final ScanPage page;
  final bool highlight;
  final VoidCallback? onRotate, onDelete, onCrop;

  @override
  Widget build(BuildContext context) {
    Widget act(String key, IconData icon, String tip, VoidCallback? f) => SizedBox(
          width: 34,
          height: 34,
          child: IconButton.filledTonal(
            key: Key(key),
            padding: EdgeInsets.zero,
            iconSize: 17,
            tooltip: tip,
            style: IconButton.styleFrom(backgroundColor: AppColors.surface2, foregroundColor: AppColors.text),
            onPressed: f,
            icon: Icon(icon),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: highlight ? Border.all(color: AppColors.accent, width: 2) : null,
        boxShadow: const [BoxShadow(color: Color(0x1A142850), blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Column(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: ColoredBox(
              color: AppColors.surface2,
              child: Center(
                child: RotatedBox(
                  key: Key('thumb_${page.id}'),
                  quarterTurns: page.rotation ~/ 90,
                  child: Image.file(
                    File(page.processedPath),
                    fit: BoxFit.contain,
                    cacheWidth: 400,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const Icon(Icons.description_outlined, color: AppColors.muted, size: 40),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Text('$number', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
          const Spacer(),
          act('crop_${page.id}', Icons.crop, 'Atur tepi', onCrop),
          const SizedBox(width: 6),
          act('rot_${page.id}', Icons.rotate_right, 'Rotasi 90°', onRotate),
          const SizedBox(width: 6),
          act('del_${page.id}', Icons.delete_outline, 'Hapus', onDelete),
        ]),
      ]),
    );
  }
}
