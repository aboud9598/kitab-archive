import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../models/app_settings.dart';
import '../models/archive_entry.dart';
import '../models/document_metadata.dart';
import '../services/archive_storage_service.dart';
import '../services/filename_formatter.dart';
import '../services/gemini_ocr_service.dart';
import '../services/pdf_service.dart';
import '../services/settings_service.dart';
import 'pdf_viewer_screen.dart';
import 'settings_screen.dart';

/// Review scanned pages, auto-extract metadata with Gemini, and save as a named PDF.
class ScanReviewScreen extends StatefulWidget {
  const ScanReviewScreen({
    super.key,
    required this.initialImagePaths,
    required this.initialFolder,
    required this.settings,
    required this.settingsService,
    required this.storageService,
    required this.ocrService,
    required this.pdfService,
  });

  final List<String> initialImagePaths;
  final String initialFolder;
  final AppSettings settings;
  final SettingsService settingsService;
  final ArchiveStorageService storageService;
  final GeminiOcrService ocrService;
  final PdfService pdfService;

  @override
  State<ScanReviewScreen> createState() => _ScanReviewScreenState();
}

class _ScanReviewScreenState extends State<ScanReviewScreen> {
  late final List<String> _pagePaths;
  late final TextEditingController _issueNumberController;
  late final TextEditingController _issueDateController;
  late final TextEditingController _subjectController;
  final ImagePicker _imagePicker = ImagePicker();

  late AppSettings _settings;
  late String _selectedFolder;
  late bool _useYearMonth;
  late ScanColorMode _colorMode;
  List<String> _folders = [];
  String _detectedSender = '';

  bool _isExtracting = false;
  bool _extractionSucceeded = false;
  String? _extractionError;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _pagePaths = List<String>.from(widget.initialImagePaths);
    _settings = widget.settings;
    _selectedFolder = widget.initialFolder.trim().isNotEmpty
        ? widget.initialFolder.trim()
        : _settings.defaultFolder;
    _useYearMonth = _settings.useYearMonthSubfolders;
    _colorMode = _settings.scanColorMode;

    _issueNumberController = TextEditingController();
    _issueDateController = TextEditingController();
    _subjectController = TextEditingController();

    _issueNumberController.addListener(_onMetadataChanged);
    _issueDateController.addListener(_onMetadataChanged);
    _subjectController.addListener(_onMetadataChanged);

    _loadFolders();
    if (_settings.hasApiKey && _pagePaths.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runGeminiExtraction();
      });
    }
  }

  @override
  void dispose() {
    _issueNumberController.dispose();
    _issueDateController.dispose();
    _subjectController.dispose();
    super.dispose();
  }

  void _onMetadataChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadFolders() async {
    final top = await widget.storageService.listFolders();
    final list = top.map((f) => f.relativePath).toList();
    if (!mounted) return;
    setState(() {
      _folders = list;
      if (_selectedFolder.isNotEmpty && !_folders.contains(_selectedFolder)) {
        _folders.insert(0, _selectedFolder);
      } else if (_selectedFolder.isEmpty && _folders.isNotEmpty) {
        _selectedFolder = _folders.first;
      }
    });
  }

  DocumentMetadata get _currentMetadata => DocumentMetadata(
        issueNumber: _issueNumberController.text.trim(),
        issueDate: _issueDateController.text.trim(),
        subject: _subjectController.text.trim(),
        sender: _detectedSender,
      );

  String get _previewFileName => FilenameFormatter.buildPdfFileName(
        _currentMetadata,
        template: _settings.filenameTemplate,
        normalizeArabicDigits: _settings.normalizeArabicDigits,
      );

  String get _previewFolderPath {
    if (!_useYearMonth) {
      return _selectedFolder.isEmpty ? 'الأرشيف' : _selectedFolder;
    }
    final (y, m) = FilenameFormatter.extractYearMonth(_issueDateController.text);
    return _selectedFolder.isEmpty ? '$y/$m' : '$_selectedFolder/$y/$m';
  }

  Future<void> _runGeminiExtraction() async {
    if (_pagePaths.isEmpty) return;
    setState(() {
      _isExtracting = true;
      _extractionError = null;
      _extractionSucceeded = false;
    });

    try {
      final result = await widget.ocrService.extractMetadata(
        imagePaths: _pagePaths,
        apiKey: _settings.geminiApiKey,
        model: _settings.geminiModel,
        normalizeArabicDigits: _settings.normalizeArabicDigits,
      );
      if (!mounted) return;
      _issueNumberController.text = result.issueNumber;
      _issueDateController.text = result.issueDate;
      _subjectController.text = result.subject;
      _detectedSender = result.sender;
      setState(() {
        _extractionSucceeded = true;
        _extractionError = null;
      });
    } on GeminiOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _extractionError = e.message;
        _extractionSucceeded = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _extractionError = 'تعذر استخراج البيانات: $e';
        _extractionSucceeded = false;
      });
    } finally {
      if (mounted) {
        setState(() => _isExtracting = false);
      }
    }
  }

  Future<void> _openSettingsForKey() async {
    final updated = await Navigator.push<AppSettings>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          initialSettings: _settings,
          settingsService: widget.settingsService,
          storageService: widget.storageService,
          ocrService: widget.ocrService,
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _settings = updated;
        _extractionError = null;
      });
      if (_settings.hasApiKey) {
        await _runGeminiExtraction();
      }
    }
  }

  Future<void> _pickDate() async {
    var initial = DateTime.now();
    final normalized = FilenameFormatter.normalizeDate(
      _issueDateController.text,
      convertDigits: true,
    );
    final parsed = DateTime.tryParse(normalized);
    if (parsed != null) {
      initial = parsed;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
      locale: const Locale('ar'),
    );
    if (picked == null) return;
    _issueDateController.text =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
  }

  Future<void> _addPages() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'إضافة صفحات أخرى',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('سكنر بالكاميرا'),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.crop_outlined),
              title: const Text('استيراد من المعرض مع قص'),
              onTap: () => Navigator.pop(context, 'scanner_gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('اختيار صور مباشرة'),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    try {
      final remaining = (_settings.maxPagesPerScan - _pagePaths.length).clamp(1, 50);
      List<String> added = [];
      if (choice == 'camera') {
        final result = await CunningDocumentScanner.scanDocuments(
          noOfPages: remaining,
          scannerSource: ScannerSource.camera,
        );
        if (result != null) added = result.images;
      } else if (choice == 'scanner_gallery') {
        final result = await CunningDocumentScanner.scanDocuments(
          noOfPages: remaining,
          scannerSource: ScannerSource.gallery,
        );
        if (result != null) added = result.images;
      } else if (choice == 'gallery') {
        final files = await _imagePicker.pickMultiImage(imageQuality: 92);
        added = files.map((f) => f.path).toList();
      }
      if (added.isNotEmpty && mounted) {
        setState(() => _pagePaths.addAll(added));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إضافة الصفحات: $e')),
      );
    }
  }

  Future<void> _createFolderQuick() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مجلد جديد'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'اسم المجلد',
            hintText: 'مثال: عقود، إدارية، مالية',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('إنشاء'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final rel = await widget.storageService.createFolder(name: name);
      await _loadFolders();
      if (!mounted) return;
      setState(() => _selectedFolder = rel);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إنشاء المجلد: $e')),
      );
    }
  }

  void _movePage(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _pagePaths.length) return;
    setState(() {
      final item = _pagePaths.removeAt(index);
      _pagePaths.insert(target, item);
    });
  }

  Future<void> _savePdf() async {
    if (_pagePaths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف صفحة واحدة على الأقل قبل الحفظ.')),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      final metadata = _currentMetadata;
      final destDir = await widget.storageService.prepareDestinationDirectory(
        baseFolderRelativePath: _selectedFolder,
        useYearMonthSubfolders: _useYearMonth,
        issueDate: metadata.issueDate,
      );
      final desiredName = FilenameFormatter.buildPdfFileName(
        metadata,
        template: _settings.filenameTemplate,
        normalizeArabicDigits: _settings.normalizeArabicDigits,
      );
      final uniqueFile = await FilenameFormatter.ensureUniqueFile(
        destDir,
        desiredName,
      );

      final savedFile = await widget.pdfService.savePdfToFile(
        imagePaths: _pagePaths,
        metadata: metadata,
        outputFile: uniqueFile,
        colorMode: _colorMode,
      );

      // Clean temporary files owned by the scanner plugin (best effort).
      try {
        await CunningDocumentScanner.cleanCache();
      } catch (_) {}

      final stat = await savedFile.stat();
      final root = await widget.storageService.getRootDirectory();
      final relPath =
          p.relative(savedFile.path, from: root.path).replaceAll('\\', '/');
      final folderRel = p
          .relative(savedFile.parent.path, from: root.path)
          .replaceAll('\\', '/');
      final archivedPdf = ArchivedPdf(
        fileName: p.basename(savedFile.path),
        relativePath: relPath,
        folderRelativePath: folderRel == '.' ? '' : folderRel,
        file: savedFile,
        sizeBytes: stat.size,
        modifiedAt: stat.modified,
      );

      if (!mounted) return;
      setState(() => _isSaving = false);
      await _showSavedDialog(archivedPdf);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('حدث خطأ أثناء حفظ PDF: $e')),
      );
    }
  }

  Future<void> _showSavedDialog(ArchivedPdf savedPdf) async {
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(
          Icons.check_circle,
          color: Color(0xFF047857),
          size: 46,
        ),
        title: const Text('تم حفظ الكتاب بصيغة PDF'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              savedPdf.fileName,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'المجلد: ${savedPdf.folderRelativePath.isEmpty ? 'الأرشيف' : savedPdf.folderRelativePath}\nالحجم: ${savedPdf.formattedSize}',
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'share'),
            child: const Text('مشاركة'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, 'open'),
            child: const Text('فتح الملف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'done'),
            child: const Text('تم'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'share') {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(savedPdf.file.path, mimeType: 'application/pdf')],
          subject: savedPdf.displayName,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } else if (action == 'open') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PdfViewerScreen(
            pdf: savedPdf,
            storageService: widget.storageService,
          ),
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } else {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('مراجعة وحفظ الكتاب (${_pagePaths.length})'),
        actions: [
          IconButton(
            tooltip: 'إضافة صفحة',
            onPressed: _addPages,
            icon: const Icon(Icons.add_a_photo_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
        children: [
          // Scanned pages strip
          _buildPagesStrip(),
          const SizedBox(height: 14),

          // Gemini AI extraction status card
          _buildAiBanner(),
          const SizedBox(height: 14),

          // Metadata fields card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        color: Color(0xFF0F4C5C),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'بيانات الكتاب',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed:
                            _isExtracting || !_settings.hasApiKey
                                ? null
                                : _runGeminiExtraction,
                        icon: const Icon(Icons.auto_awesome, size: 17),
                        label: const Text('إعادة القراءة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _issueNumberController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'رقم العدد',
                      hintText: 'مثال: 124/أ/2026',
                      prefixIcon: Icon(Icons.tag_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _issueDateController,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: 'تاريخ الإصدار',
                      hintText: 'YYYY-MM-DD',
                      prefixIcon: const Icon(Icons.calendar_today_outlined),
                      suffixIcon: IconButton(
                        tooltip: 'اختيار من التقويم',
                        onPressed: _pickDate,
                        icon: const Icon(Icons.edit_calendar_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _subjectController,
                    maxLines: 2,
                    minLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'موضوع الكتاب',
                      hintText: 'اكتب عنوان أو موضوع الكتاب الرسمي',
                      prefixIcon: Icon(Icons.subject_outlined),
                      alignLabelWithHint: true,
                    ),
                  ),
                  if (_detectedSender.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(
                          Icons.account_balance_outlined,
                          size: 16,
                          color: Color(0xFF64748B),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'الجهة المرسلة: $_detectedSender',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Live filename preview
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF6EE7B7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.picture_as_pdf_outlined,
                      size: 18,
                      color: Color(0xFF047857),
                    ),
                    SizedBox(width: 6),
                    Text(
                      'اسم ملف PDF النهائي',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF065F46),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _previewFileName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'المسار: $_previewFolderPath/',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF047857),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Save destination & scan filter card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'خيارات الحفظ',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _folders.contains(_selectedFolder)
                              ? _selectedFolder
                              : (_folders.isNotEmpty ? _folders.first : null),
                          decoration: const InputDecoration(
                            labelText: 'حفظ داخل مجلد',
                            prefixIcon: Icon(Icons.folder_outlined),
                          ),
                          items: _folders
                              .map(
                                (f) => DropdownMenuItem(
                                  value: f,
                                  child: Text(f),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _selectedFolder = val);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        tooltip: 'مجلد جديد',
                        onPressed: _createFolderQuick,
                        icon: const Icon(Icons.create_new_folder_outlined),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _useYearMonth,
                    onChanged: (val) => setState(() => _useYearMonth = val),
                    title: const Text(
                      'فرز تلقائي في مجلد السنة / الشهر',
                      style: TextStyle(fontSize: 14),
                    ),
                    subtitle: Text(
                      _previewFolderPath,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<ScanColorMode>(
                    initialValue: _colorMode,
                    decoration: const InputDecoration(
                      labelText: 'وضوح وألوان الصفحات',
                      prefixIcon: Icon(Icons.tune_outlined),
                    ),
                    items: ScanColorMode.values
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(m.labelAr),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _colorMode = val);
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: FilledButton.icon(
            onPressed: _isSaving ? null : _savePdf,
            icon: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.picture_as_pdf_outlined),
            label: Text(_isSaving ? 'جارٍ إنشاء وحفظ PDF...' : 'حفظ كملف PDF'),
          ),
        ),
      ),
    );
  }

  Widget _buildPagesStrip() {
    return SizedBox(
      height: 158,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _pagePaths.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          if (index == _pagePaths.length) {
            return InkWell(
              onTap: _addPages,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 104,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF94A3B8),
                    style: BorderStyle.solid,
                  ),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_circle_outline,
                      size: 30,
                      color: Color(0xFF0F4C5C),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'إضافة صفحة',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F4C5C),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final path = _pagePaths[index];
          return Container(
            width: 112,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(
                    File(path),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Center(
                      child: Icon(Icons.broken_image_outlined),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    left: 4,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          setState(() => _pagePaths.removeAt(index));
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_pagePaths.length > 1)
                    Positioned(
                      bottom: 4,
                      left: 4,
                      right: 4,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (index > 0)
                            _PageReorderBtn(
                              icon: Icons.chevron_right,
                              onTap: () => _movePage(index, -1),
                            )
                          else
                            const SizedBox(width: 24),
                          if (index < _pagePaths.length - 1)
                            _PageReorderBtn(
                              icon: Icons.chevron_left,
                              onTap: () => _movePage(index, 1),
                            )
                          else
                            const SizedBox(width: 24),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAiBanner() {
    if (_isExtracting) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF0F9FF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFBAE6FD)),
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'جارٍ قراءة رقم العدد والتاريخ وموضوع الكتاب بالذكاء الاصطناعي...',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0369A1),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (!_settings.hasApiKey) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFCD34D)),
        ),
        child: Row(
          children: [
            const Icon(Icons.key_outlined, color: Color(0xFFB45309)),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'أضف مفتاح Gemini API لاستخراج البيانات تلقائياً، أو أدخلها يدوياً بالأسفل.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF92400E)),
              ),
            ),
            TextButton(
              onPressed: _openSettingsForKey,
              child: const Text('الإعدادات'),
            ),
          ],
        ),
      );
    }

    if (_extractionError != null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFCA5A5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFB91C1C)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _extractionError!,
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF991B1B)),
              ),
            ),
            TextButton(
              onPressed: _runGeminiExtraction,
              child: const Text('إعادة'),
            ),
          ],
        ),
      );
    }

    if (_extractionSucceeded) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: const Row(
          children: [
            Icon(Icons.auto_awesome, size: 18, color: Color(0xFF047857)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'تم استخراج بيانات الكتاب تلقائياً — راجعها وعدّلها إذا لزم قبل الحفظ.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF065F46)),
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

class _PageReorderBtn extends StatelessWidget {
  const _PageReorderBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.6),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(icon, size: 18, color: Colors.white),
        ),
      ),
    );
  }
}
