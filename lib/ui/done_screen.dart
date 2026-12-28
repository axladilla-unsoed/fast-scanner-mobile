import 'package:material_ui/material_ui.dart';

import '../storage/document_saver.dart';
import '../theme/app_theme.dart';
import 'save_sheet.dart';

class DoneScreen extends StatelessWidget {
  const DoneScreen({
    super.key,
    required this.outcome,
    required this.onOpen,
    required this.onShare,
    required this.onScanAgain,
    required this.onHome,
  });
  final SaveOutcome outcome;
  final VoidCallback onOpen, onShare, onScanAgain, onHome;

  @override
  Widget build(BuildContext context) {
    final o = outcome;
    final name = (o.format == ExportFormat.pdf
            ? '${o.name}${o.paper == null ? '' : ' · ${o.paper!.shortName}'}'
            : (o.pages > 1 ? '${o.name} (+${o.pages - 1} file)' : o.name)) +
        ' · ${o.dpi} DPI';
    final secs = o.elapsed == null ? null : o.elapsed!.inMilliseconds / 1000;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: 92,
              height: 92,
              decoration: const BoxDecoration(color: AppColors.ok, shape: BoxShape.circle),
              child: const Icon(Icons.check_rounded, color: Colors.white, size: 54),
            ),
            const SizedBox(height: 16),
            const Text('Tersimpan', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: AppColors.muted)),
            if (secs != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [BoxShadow(color: Color(0x1A142850), blurRadius: 3, offset: Offset(0, 1))],
                ),
                child: Text(
                  'Total waktu: ${secs.toStringAsFixed(1).replaceAll('.', ',')} dtk '
                  '${secs <= 15 ? '✅ di bawah target 15 dtk' : '⚠️ di atas target 15 dtk'}',
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ],
            const SizedBox(height: 28),
            Row(children: [
              Expanded(child: FilledButton.tonal(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: onOpen,
                child: const Text('Buka'),
              )),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(onPressed: onShare, child: const Text('Bagikan'))),
            ]),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: onScanAgain,
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Scan lagi'),
              ),
            ),
            TextButton(onPressed: onHome, child: const Text('Ke daftar dokumen')),
          ]),
        ),
      ),
    );
  }
}
