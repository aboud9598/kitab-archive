import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/archive_entry.dart';
import '../services/archive_storage_service.dart';

/// In-app PDF preview screen with sharing, printing, renaming, and deletion.
class PdfViewerScreen extends StatefulWidget {
  const PdfViewerScreen({
    super.key,
    required this.pdf,
    required this.storageService,
  });

  final ArchivedPdf pdf;
  final ArchiveStorageService storageService;

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  late ArchivedPdf _currentPdf;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _currentPdf = widget.pdf;
  }

  Future<void> _sharePdf() async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(_currentPdf.file.path, mimeType: 'application/pdf')],
        subject: _currentPdf.displayName,
        text: _currentPdf.displayName,
      ),
    );
  }

  Future<void> _renamePdf() async {
    final controller = TextEditingController(text: _currentPdf.displayName);
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إعادة تسمية الملف'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'اسم الملف (بدون .pdf)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );

    if (newName == null || newName.isEmpty || !mounted) return;
    try {
      final renamed =
          await widget.storageService.renamePdf(_currentPdf, newName);
      final stat = await renamed.stat();
      setState(() {
        _changed = true;
        _currentPdf = ArchivedPdf(
          fileName: renamed.uri.pathSegments.last,
          relativePath: _currentPdf.folderRelativePath.isEmpty
              ? renamed.uri.pathSegments.last
              : '${_currentPdf.folderRelativePath}/${renamed.uri.pathSegments.last}',
          folderRelativePath: _currentPdf.folderRelativePath,
          file: renamed,
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
        );
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تغيير اسم الملف بنجاح.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تغيير الاسم: $e')),
      );
    }
  }

  Future<void> _deletePdf() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الملف'),
        content: Text('هل تريد حذف الكتاب:\n${_currentPdf.fileName} ؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB91C1C),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.storageService.deletePdf(_currentPdf);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.pop(context, _changed);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _currentPdf.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          actions: [
            IconButton(
              tooltip: 'مشاركة',
              onPressed: _sharePdf,
              icon: const Icon(Icons.share_outlined),
            ),
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'rename') _renamePdf();
                if (value == 'delete') _deletePdf();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'rename',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.edit_outlined),
                    title: Text('إعادة تسمية'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading:
                        Icon(Icons.delete_outline, color: Color(0xFFB91C1C)),
                    title: Text(
                      'حذف الملف',
                      style: TextStyle(color: Color(0xFFB91C1C)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: PdfPreview(
          build: (_) => _currentPdf.file.readAsBytes(),
          pdfFileName: _currentPdf.fileName,
          allowPrinting: true,
          allowSharing: true,
          canChangeOrientation: false,
          canChangePageFormat: false,
          canDebug: false,
          loadingWidget: const Center(
            child: CircularProgressIndicator(),
          ),
          onError: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'تعذر فتح ملف PDF:\n$error',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
