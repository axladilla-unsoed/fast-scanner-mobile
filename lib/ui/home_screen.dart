import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../storage/document_store.dart';
import '../theme/app_theme.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, this.onScan, this.onShare, this.onOpen});

  final VoidCallback? onScan;
  final void Function(SavedDoc)? onShare;
  final void Function(SavedDoc)? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docs = ref.watch(documentListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('FastScan')),
      body: docs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal membaca dokumen: $e')),
        data: (list) => list.isEmpty
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Belum ada dokumen.', style: TextStyle(fontSize: 15, color: AppColors.muted)),
                  SizedBox(height: 4),
                  Text('Tekan Scan untuk mulai.', style: TextStyle(fontSize: 15, color: AppColors.muted)),
                ]),
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                itemCount: list.length,
                itemBuilder: (_, i) => _DocTile(doc: list[i], onShare: onShare, onOpen: onOpen),
              ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: FloatingActionButton.extended(
          onPressed: onScan,
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Scan'),
          shape: const StadiumBorder(),
        ),
      ),
    );
  }
}

class _DocTile extends StatelessWidget {
  const _DocTile({required this.doc, this.onShare, this.onOpen});
  final SavedDoc doc;
  final void Function(SavedDoc)? onShare;
  final void Function(SavedDoc)? onOpen;

  @override
  Widget build(BuildContext context) {
    final isPdf = doc.name.toLowerCase().endsWith('.pdf');
    return Card(
      child: ListTile(
        onTap: onOpen == null ? null : () => onOpen!(doc),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: Container(
          width: 44,
          height: 58,
          decoration: BoxDecoration(
            color: AppColors.surface2,
            border: Border.all(color: AppColors.line),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: AppColors.accent),
        ),
        title: Text(doc.name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: Text('${doc.pages} hlm · ${formatBytes(doc.bytes)} · ${formatWhen(doc.created)}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        trailing: IconButton(
          tooltip: 'Bagikan',
          icon: const Icon(Icons.ios_share),
          onPressed: onShare == null ? null : () => onShare!(doc),
        ),
      ),
    );
  }
}
