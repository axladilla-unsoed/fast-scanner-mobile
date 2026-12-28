String _z(int n) => n.toString().padLeft(2, '0');

/// `scan_YYYYMMDD_HHMMSS`
String baseName(DateTime t) =>
    'scan_${t.year}${_z(t.month)}${_z(t.day)}_${_z(t.hour)}${_z(t.minute)}${_z(t.second)}';

String pdfName(DateTime t) => '${baseName(t)}.pdf';

/// [page] mulai dari 1.
String jpgName(DateTime t, int page) => '${baseName(t)}_hal$page.jpg';
