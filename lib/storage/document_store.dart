import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Dokumen yang sudah tersimpan di folder app.
class SavedDoc {
  const SavedDoc({required this.path, required this.pages, required this.bytes, required this.created});
  final String path;
  final int pages;
  final int bytes;
  final DateTime created;

  String get name => path.split('/').last;
}

final _pageRe = RegExp(r'/Type\s*/Page(?![s\w])');

class DocumentStore {
  DocumentStore({Future<Directory> Function()? baseDir}) : _baseDir = baseDir ?? getApplicationDocumentsDirectory;
  final Future<Directory> Function() _baseDir;

  /// Folder `scans/` (dibuat bila belum ada).
  Future<Directory> scansDir() async {
    final d = Directory('${(await _baseDir()).path}/scans');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// PDF & JPG tersimpan, terbaru dulu.
  Future<List<SavedDoc>> list() async {
    final d = await scansDir();
    final docs = <SavedDoc>[];
    for (final e in d.listSync().whereType<File>()) {
      final lower = e.path.toLowerCase();
      if (!lower.endsWith('.pdf') && !lower.endsWith('.jpg')) continue;
      final st = e.statSync();
      final pages = lower.endsWith('.pdf') ? _pageRe.allMatches(String.fromCharCodes(e.readAsBytesSync())).length : 1;
      docs.add(SavedDoc(path: e.path, pages: pages, bytes: st.size, created: st.modified));
    }
    docs.sort((a, b) => b.created.compareTo(a.created));
    return docs;
  }

  /// Hapus permanen. Berkas yang sudah tidak ada diabaikan.
  Future<void> delete(List<SavedDoc> docs) async {
    for (final d in docs) {
      try {
        File(d.path).deleteSync();
      } catch (_) {}
    }
  }

  /// Ganti nama (ekstensi tetap). Karakter terlarang → `_`.
  /// Melempar [RenameError] bila kosong atau sudah dipakai dokumen lain.
  Future<SavedDoc> rename(SavedDoc doc, String newBase) async {
    final base = newBase.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (base.isEmpty) throw const RenameError('Nama tidak boleh kosong');
    final dot = doc.name.lastIndexOf('.');
    final ext = dot < 0 ? '' : doc.name.substring(dot);
    final dir = doc.path.substring(0, doc.path.length - doc.name.length);
    final target = '$dir$base$ext';
    if (target == doc.path) return doc;
    if (File(target).existsSync()) throw const RenameError('Nama sudah dipakai dokumen lain');
    File(doc.path).renameSync(target);
    return SavedDoc(path: target, pages: doc.pages, bytes: doc.bytes, created: doc.created);
  }
}

class RenameError implements Exception {
  const RenameError(this.message);
  final String message;
  @override
  String toString() => message;
}

int totalBytes(List<SavedDoc> docs) => docs.fold(0, (s, d) => s + d.bytes);

final documentStoreProvider = Provider<DocumentStore>((_) => DocumentStore());

final documentListProvider = FutureProvider<List<SavedDoc>>((ref) => ref.watch(documentStoreProvider).list());

/// 1400000 → "1,4 MB", 400000 → "400 KB".
String formatBytes(int b) {
  if (b >= 1000000) return '${(b / 1000000).toStringAsFixed(1).replaceAll('.', ',')} MB';
  return '${(b / 1000).round()} KB';
}

const _bulan = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];

/// "28 Des, 09.05"
String formatWhen(DateTime t) =>
    '${t.day} ${_bulan[t.month - 1]}, ${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}';
