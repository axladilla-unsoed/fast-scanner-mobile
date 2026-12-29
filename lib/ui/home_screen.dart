import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../storage/document_store.dart';
import '../theme/app_theme.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.onScan, this.onShare, this.onOpen});

  final VoidCallback? onScan;
  final void Function(SavedDoc)? onShare;
  final void Function(SavedDoc)? onOpen;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Path dokumen terpilih; null = bukan mode pilih.
  Set<String>? _sel;

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(milliseconds: 1600)));

  void _toggle(SavedDoc d) => setState(() {
        final s = _sel!;
        s.contains(d.path) ? s.remove(d.path) : s.add(d.path);
        if (s.isEmpty) _sel = null;
      });

  Future<void> _delete(List<SavedDoc> docs) async {
    if (docs.isEmpty) return;
    final one = docs.length == 1;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(one ? 'Hapus dokumen?' : 'Hapus ${docs.length} dokumen?'),
        content: Text('${one ? '${docs.single.name}\n' : ''}'
            'File dihapus permanen dari HP (±${formatBytes(totalBytes(docs))}). '
            'Salinan yang sudah dibagikan tidak terpengaruh.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await ref.read(documentStoreProvider).delete(docs);
    setState(() => _sel = null);
    ref.invalidate(documentListProvider);
    if (mounted) _toast(one ? 'Dokumen dihapus' : '${docs.length} dokumen dihapus');
  }

  Future<void> _rename(SavedDoc d) async {
    final dot = d.name.lastIndexOf('.');
    final ctrl = TextEditingController(text: dot < 0 ? d.name : d.name.substring(0, dot));
    ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    String? err;
    final done = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Ganti nama'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(errorText: err, suffixText: dot < 0 ? null : d.name.substring(dot)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            FilledButton(
              onPressed: () async {
                try {
                  await ref.read(documentStoreProvider).rename(d, ctrl.text);
                  if (c.mounted) Navigator.pop(c, true);
                } on RenameError catch (e) {
                  setD(() => err = e.message);
                }
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (done != true) return;
    ref.invalidate(documentListProvider);
    if (mounted) _toast('Nama diganti');
  }

  Future<void> _menu(SavedDoc d) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true, // tinggi sesuai isi; di layar pendek bisa digulir
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(d.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
          for (final (key, icon, label) in [
            ('open', Icons.description_outlined, 'Buka'),
            ('share', Icons.ios_share, 'Bagikan'),
            ('rename', Icons.edit_outlined, 'Ganti nama'),
            ('select', Icons.check_circle_outline, 'Pilih beberapa'),
            ('delete', Icons.delete_outline, 'Hapus'),
          ])
            ListTile(
              leading: Icon(icon, color: key == 'delete' ? AppColors.danger : null),
              title: Text(label, style: TextStyle(color: key == 'delete' ? AppColors.danger : null)),
              onTap: () => Navigator.pop(c, key),
            ),
        ])),
      ),
    );
    if (!mounted) return;
    switch (a) {
      case 'open':
        widget.onOpen?.call(d);
      case 'share':
        widget.onShare?.call(d);
      case 'rename':
        await _rename(d);
      case 'select':
        setState(() => _sel = {d.path});
      case 'delete':
        await _delete([d]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final docs = ref.watch(documentListProvider);
    final all = docs.value ?? const <SavedDoc>[];
    final sel = _sel;
    return PopScope(
      canPop: sel == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _sel = null);
      },
      child: Scaffold(
        appBar: sel == null
            ? AppBar(
                title: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                  Image.asset('assets/branding/logo_mark.png', key: const Key('appLogo'), width: 34, height: 34),
                  const Text('FastScan'),
                ]),
              )
            : AppBar(
                leading: IconButton(
                    key: const Key('selCancel'), icon: const Icon(Icons.close), onPressed: () => setState(() => _sel = null)),
                title: Text('${sel.length} dipilih'),
                actions: [
                  TextButton(onPressed: () => setState(() => _sel = {for (final d in all) d.path}), child: const Text('Semua')),
                  IconButton(
                    key: const Key('selDelete'),
                    tooltip: 'Hapus',
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    onPressed: () => _delete([for (final d in all) if (sel.contains(d.path)) d]),
                  ),
                ],
              ),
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                  itemCount: list.length + 1,
                  itemBuilder: (_, i) {
                    if (i == 0) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                        child: Text('${list.length} dokumen · ${formatBytes(totalBytes(list))} di HP',
                            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      );
                    }
                    final d = list[i - 1];
                    return _DocTile(
                      doc: d,
                      selected: sel?.contains(d.path),
                      onTap: () => sel != null ? _toggle(d) : widget.onOpen?.call(d),
                      onLongPress: () => sel != null ? _toggle(d) : setState(() => _sel = {d.path}),
                      onMore: () => _menu(d),
                    );
                  },
                ),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        floatingActionButton: sel != null
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: FloatingActionButton.extended(
                  onPressed: widget.onScan,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Scan'),
                  shape: const StadiumBorder(),
                ),
              ),
      ),
    );
  }
}

class _DocTile extends StatelessWidget {
  const _DocTile({required this.doc, this.selected, this.onTap, this.onLongPress, this.onMore});
  final SavedDoc doc;

  /// null = bukan mode pilih.
  final bool? selected;
  final VoidCallback? onTap, onLongPress, onMore;

  @override
  Widget build(BuildContext context) {
    final isPdf = doc.name.toLowerCase().endsWith('.pdf');
    final on = selected ?? false;
    return Card(
      color: on ? const Color(0xFFEEF5FF) : null,
      shape: on
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.accent, width: 2))
          : null,
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: Row(mainAxisSize: MainAxisSize.min, children: [
          if (selected != null)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child:
                  Icon(on ? Icons.check_circle : Icons.radio_button_unchecked, color: on ? AppColors.accent : AppColors.muted),
            ),
          Container(
            width: 44,
            height: 58,
            decoration: BoxDecoration(
              color: AppColors.surface2,
              border: Border.all(color: AppColors.line),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: AppColors.accent),
          ),
        ]),
        title: Text(doc.name,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: Text('${doc.pages} hlm · ${formatBytes(doc.bytes)} · ${formatWhen(doc.created)}',
            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        trailing:
            selected != null ? null : IconButton(tooltip: 'Lainnya', icon: const Icon(Icons.more_vert), onPressed: onMore),
      ),
    );
  }
}
