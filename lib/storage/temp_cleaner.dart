import 'dart:io';

/// Dipanggil saat aplikasi mulai: sesi tidak dipulihkan, jadi sisa sesi sebelumnya
/// (foto mentah, halaman, hasil jahitan, potongan Presisi) aman dihapus.
/// Mengosongkan [session] dan foto kamera mentah (*.jpg) langsung di [tmp];
/// subfolder lain (mis. salinan share) tidak disentuh. Mengembalikan byte yang dibebaskan.
int cleanTempOnStart(Directory tmp, Directory session) {
  var freed = 0;
  void del(File f) {
    try {
      final n = f.lengthSync();
      f.deleteSync();
      freed += n;
    } catch (_) {}
  }

  if (session.existsSync()) {
    for (final e in session.listSync(recursive: true).whereType<File>()) {
      del(e);
    }
  }
  if (tmp.existsSync()) {
    for (final e in tmp.listSync().whereType<File>()) {
      if (e.path.toLowerCase().endsWith('.jpg')) del(e);
    }
  }
  return freed;
}
