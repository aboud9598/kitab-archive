import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/app_settings.dart';
import '../models/archive_entry.dart';
import '../services/app_lock_service.dart';
import '../services/archive_storage_service.dart';
import '../services/gemini_ocr_service.dart';
import '../services/pdf_service.dart';
import '../services/scanner_helper.dart';
import '../services/settings_service.dart';
import 'page_preview_screen.dart';
import 'pdf_viewer_screen.dart';
import 'scan_review_screen.dart';
import 'settings_screen.dart';

/// Main Arabic folder-based archive browser with search, privacy lock status,
/// and smart document scanner launching directly into preview mode.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.storageService,
    required this.settingsService,
    required this.ocrService,
    required this.pdfService,
    required this.appLockService,
    this.onSettingsChanged,
  });

  final ArchiveStorageService storageService;
  final SettingsService settingsService;
  final GeminiOcrService ocrService;
  final PdfService pdfService;
  final AppLockService appLockService;
  final void Function(AppSettings settings, bool hasPin)? onSettingsChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();
  final DateFormat _dateFormat = DateFormat('yyyy/MM/dd HH:mm');

  AppSettings _settings = const AppSettings();
  String _currentPath = '';
  List<ArchiveFolder> _folders = [];
  List<ArchivedPdf> _pdfs = [];
  int _totalPdfs = 0;
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final loadedSettings = await widget.settingsService.load();
    await widget.storageService.getRootDirectory();
    if (!mounted) return;
    setState(() => _settings = loadedSettings);
    await _refreshDirectory();
  }

  Future<void> _refreshDirectory() async {
    setState(() => _isLoading = true);
    try {
      final total = await widget.storageService.totalPdfCount();
      if (_searchQuery.trim().isNotEmpty) {
        final results = await widget.storageService.searchPdfs(_searchQuery);
        if (!mounted) return;
        setState(() {
          _folders = [];
          _pdfs = results;
          _totalPdfs = total;
          _isLoading = false;
        });
      } else {
        final folders =
            await widget.storageService.listFolders(relativePath: _currentPath);
        final pdfs =
            await widget.storageService.listPdfs(relativePath: _currentPath);
        if (!mounted) return;
        setState(() {
          _folders = folders;
          _pdfs = pdfs;
          _totalPdfs = total;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحميل المجلدات: $e')),
      );
    }
  }

  void _openFolder(String relativePath) {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _currentPath = relativePath;
    });
    _refreshDirectory();
  }

  void _goUpOneLevel() {
    if (_currentPath.isEmpty) return;
    final parts = _currentPath.split('/')..removeLast();
    _openFolder(parts.join('/'));
  }

  Future<void> _openSettings() async {
    final updated = await Navigator.push<AppSettings>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          initialSettings: _settings,
          settingsService: widget.settingsService,
          storageService: widget.storageService,
          ocrService: widget.ocrService,
          appLockService: widget.appLockService,
        ),
      ),
    );
    if (updated != null && mounted) {
      final hasPin = await widget.appLockService.hasPin();
      if (!mounted) return;
      setState(() => _settings = updated);
      widget.onSettingsChanged?.call(updated, hasPin);
    }
    await _refreshDirectory();
  }

  Future<void> _showScanSheet() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.document_scanner_outlined,
                      color: Color(0xFF0F4C5C),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'مسح كتاب جديد',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'التقاط تلقائي وتشذيب الحواف وتحسين الجودة ثم معاينة',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE0F2FE),
                  child: Icon(Icons.camera_alt_outlined,
                      color: Color(0xFF0F4C5C)),
                ),
                title: const Text(
                  'التقاط تلقائي وسكنر ذكي بالكاميرا',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'قص الحواف تلقائياً، تحسين الصورة، وإضافة الأوليات',
                ),
                onTap: () => Navigator.pop(context, 'camera'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFECFDF5),
                  child: Icon(Icons.crop_outlined, color: Color(0xFF047857)),
                ),
                title: const Text(
                  'استيراد من المعرض مع قص وتحسين',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('اختيار صور وتعديل حواف الكتاب قبل الحفظ'),
                onTap: () => Navigator.pop(context, 'scanner_gallery'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFF1F5F9),
                  child: Icon(Icons.photo_library_outlined,
                      color: Color(0xFF334155)),
                ),
                title: const Text(
                  'اختيار صور سريعة من المعرض',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('فتح مباشرة في وضعية المعاينة والفلتر'),
                onTap: () => Navigator.pop(context, 'gallery'),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null || !mounted) return;
    await _startScan(source);
  }

  Future<void> _startScan(String source) async {
    try {
      List<String> images = [];
      AppLockService.suppressNextResumeLock = true;
      if (source == 'camera') {
        images = await ScannerHelper.scanPages(
          maxPages: _settings.maxPagesPerScan,
          source: ScannerSource.cameraAndGallery,
        );
      } else if (source == 'scanner_gallery') {
        images = await ScannerHelper.scanPages(
          maxPages: _settings.maxPagesPerScan,
          source: ScannerSource.gallery,
        );
      } else if (source == 'gallery') {
        final files = await _imagePicker.pickMultiImage(imageQuality: 95);
        images = files.map((f) => f.path).toList();
      }

      if (!mounted || images.isEmpty) return;

      // Open full preview mode right after cropping so the user inspects the
      // enhanced/filtered image, rotates if needed, and adds 2nd/3rd pages (الأوليات).
      final previewResult = await Navigator.push<PagePreviewResult>(
        context,
        MaterialPageRoute(
          builder: (_) => PagePreviewScreen(
            initialPagePaths: images,
            initialColorMode: _settings.scanColorMode,
            maxPages: _settings.maxPagesPerScan,
            confirmButtonLabel: 'متابعة لبيانات الكتاب والحفظ',
          ),
        ),
      );
      if (!mounted || previewResult == null || previewResult.pagePaths.isEmpty) {
        return;
      }

      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => ScanReviewScreen(
            initialImagePaths: previewResult.pagePaths,
            initialQuarterTurns: previewResult.pageQuarterTurns,
            initialColorMode: previewResult.colorMode,
            initialFolder: _currentPath.isNotEmpty
                ? _currentPath.split('/').first
                : _settings.defaultFolder,
            settings: _settings,
            settingsService: widget.settingsService,
            storageService: widget.storageService,
            ocrService: widget.ocrService,
            pdfService: widget.pdfService,
            appLockService: widget.appLockService,
          ),
        ),
      );
      if (saved == true && mounted) {
        await _refreshDirectory();
      }
    } on CunningDocumentScannerException catch (e) {
      if (!mounted) return;
      final msg = e.code == 'permission_denied'
          ? 'يرجى السماح للتطبيق باستخدام الكاميرا من إعدادات الجهاز.'
          : 'تعذر فتح السكنر: ${e.message.isNotEmpty ? e.message : e.code}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('حدث خطأ: $e')),
      );
    }
  }

  Future<void> _createFolderDialog() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إنشاء مجلد جديد'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'اسم المجلد',
            hintText: 'مثال: كتب رسمية، عقود، مالية',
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
      await widget.storageService.createFolder(
        name: name,
        parentRelativePath: _currentPath,
      );
      await _refreshDirectory();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إنشاء المجلد: $e')),
      );
    }
  }

  Future<void> _confirmDeleteFolder(ArchiveFolder folder) async {
    final hasFiles = folder.pdfCount > 0 || folder.subfolderCount > 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف المجلد'),
        content: Text(
          hasFiles
              ? 'المجلد "${folder.name}" يحتوي على ${folder.pdfCount} كتاب. هل تريد حذفه مع كل الملفات بداخله؟'
              : 'هل تريد حذف المجلد الفارغ "${folder.name}"؟',
        ),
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
    await widget.storageService.deleteFolder(folder, recursive: hasFiles);
    await _refreshDirectory();
  }

  Future<void> _openPdf(ArchivedPdf pdf) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PdfViewerScreen(
          pdf: pdf,
          storageService: widget.storageService,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _refreshDirectory();
    }
  }

  Future<void> _sharePdf(ArchivedPdf pdf) async {
    AppLockService.suppressNextResumeLock = true;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(pdf.file.path, mimeType: 'application/pdf')],
        subject: pdf.displayName,
        text: pdf.displayName,
      ),
    );
  }

  Future<void> _renamePdf(ArchivedPdf pdf) async {
    final controller = TextEditingController(text: pdf.displayName);
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إعادة تسمية الكتاب'),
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
      await widget.storageService.renamePdf(pdf, newName);
      await _refreshDirectory();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تغيير الاسم: $e')),
      );
    }
  }

  Future<void> _movePdf(ArchivedPdf pdf) async {
    final allFolders = await widget.storageService.listAllFolderPaths();
    if (!mounted) return;
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('نقل الكتاب إلى مجلد'),
        children: allFolders
            .map(
              (path) => SimpleDialogOption(
                onPressed: () => Navigator.pop(context, path),
                child: Row(
                  children: [
                    const Icon(
                      Icons.folder_outlined,
                      size: 20,
                      color: Color(0xFF0F4C5C),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(path)),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (selected == null || selected == pdf.folderRelativePath || !mounted) {
      return;
    }
    await widget.storageService.movePdf(pdf, selected);
    await _refreshDirectory();
  }

  Future<void> _deletePdf(ArchivedPdf pdf) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الكتاب'),
        content: Text('هل تريد حذف الملف:\n${pdf.fileName} ؟'),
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
    await widget.storageService.deletePdf(pdf);
    await _refreshDirectory();
  }

  @override
  Widget build(BuildContext context) {
    final breadcrumbs =
        _currentPath.isEmpty ? <String>[] : _currentPath.split('/');

    return PopScope(
      canPop: _currentPath.isEmpty && _searchQuery.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_searchQuery.isNotEmpty) {
          _searchController.clear();
          setState(() => _searchQuery = '');
          _refreshDirectory();
        } else if (_currentPath.isNotEmpty) {
          _goUpOneLevel();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _currentPath.isNotEmpty
              ? IconButton(
                  tooltip: 'رجوع',
                  onPressed: _goUpOneLevel,
                  icon: const Icon(Icons.arrow_back),
                )
              : null,
          title: Row(
            children: [
              Flexible(
                child: Text(
                  _currentPath.isEmpty ? 'أرشيف الكتب' : breadcrumbs.last,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (_currentPath.isEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0F2FE),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$_totalPdfs',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F4C5C),
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            IconButton(
              tooltip: _settings.appLockEnabled
                  ? 'التطبيق محمي برمز PIN'
                  : 'تفعيل قفل الخصوصية',
              onPressed: _openSettings,
              icon: Icon(
                _settings.appLockEnabled
                    ? Icons.lock_rounded
                    : Icons.lock_open_outlined,
                color: _settings.appLockEnabled
                    ? const Color(0xFF0F766E)
                    : null,
              ),
            ),
            IconButton(
              tooltip: 'مجلد جديد',
              onPressed: _createFolderDialog,
              icon: const Icon(Icons.create_new_folder_outlined),
            ),
            IconButton(
              tooltip: 'الإعدادات',
              onPressed: _openSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _refreshDirectory,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Search box
                      TextField(
                        controller: _searchController,
                        onChanged: (value) {
                          setState(() => _searchQuery = value);
                          _refreshDirectory();
                        },
                        decoration: InputDecoration(
                          hintText: 'ابحث برقم العدد أو التاريخ أو الموضوع...',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                    _refreshDirectory();
                                  },
                                  icon: const Icon(Icons.clear),
                                )
                              : null,
                        ),
                      ),
                      if (breadcrumbs.isNotEmpty && _searchQuery.isEmpty) ...[
                        const SizedBox(height: 10),
                        _buildBreadcrumbBar(breadcrumbs),
                      ],
                      if (!_settings.hasApiKey &&
                          _currentPath.isEmpty &&
                          _searchQuery.isEmpty) ...[
                        const SizedBox(height: 12),
                        _buildApiKeyBanner(),
                      ],
                      if (!_settings.appLockEnabled &&
                          _currentPath.isEmpty &&
                          _searchQuery.isEmpty) ...[
                        const SizedBox(height: 10),
                        _buildPrivacyHintBanner(),
                      ],
                    ],
                  ),
                ),
              ),
              if (_isLoading)
                const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_folders.isEmpty && _pdfs.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _buildEmptyState(),
                )
              else ...[
                if (_folders.isNotEmpty) ...[
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(18, 10, 18, 8),
                      child: Text(
                        'المجلدات',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.75,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildFolderCard(_folders[index]),
                        childCount: _folders.length,
                      ),
                    ),
                  ),
                ],
                if (_pdfs.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                      child: Text(
                        _searchQuery.trim().isNotEmpty
                            ? 'نتائج البحث (${_pdfs.length})'
                            : 'الكتب المحفوظة (${_pdfs.length})',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                    sliver: SliverList.separated(
                      itemCount: _pdfs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) =>
                          _buildPdfTile(_pdfs[index]),
                    ),
                  ),
                ] else
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _showScanSheet,
          backgroundColor: const Color(0xFF0F4C5C),
          foregroundColor: Colors.white,
          icon: const Icon(Icons.document_scanner_outlined),
          label: const Text(
            'سكنر كتاب',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }

  Widget _buildBreadcrumbBar(List<String> segments) {
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          ActionChip(
            visualDensity: VisualDensity.compact,
            label: const Text('الأرشيف'),
            onPressed: () => _openFolder(''),
          ),
          for (var i = 0; i < segments.length; i++) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 2),
              child:
                  Icon(Icons.chevron_left, size: 18, color: Color(0xFF94A3B8)),
            ),
            ActionChip(
              visualDensity: VisualDensity.compact,
              label: Text(segments[i]),
              onPressed: () =>
                  _openFolder(segments.sublist(0, i + 1).join('/')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildApiKeyBanner() {
    return Card(
      color: const Color(0xFFFFFBEB),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFFCD34D)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.auto_awesome_outlined, color: Color(0xFFB45309)),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'فعّل قراءة الكتب بالذكاء الاصطناعي',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: Color(0xFF78350F),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'أضف مفتاح Gemini API مجاناً من الإعدادات ليقرأ الموضوع والعدد والتاريخ تلقائياً.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _openSettings,
              child: const Text('إعداد'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrivacyHintBanner() {
    return Card(
      color: const Color(0xFFF0FDFA),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF99F6E4)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.shield_outlined,
                color: Color(0xFF0F766E), size: 22),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'اجعل البرنامج خاصاً: فعّل قفل PIN والبصمة من الإعدادات.',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF115E59),
                ),
              ),
            ),
            TextButton(
              onPressed: _openSettings,
              child: const Text('تفعيل'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFolderCard(ArchiveFolder folder) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openFolder(folder.relativePath),
        onLongPress: () => _confirmDeleteFolder(folder),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Icon(
                    Icons.folder_rounded,
                    color: Color(0xFF0F4C5C),
                    size: 28,
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _confirmDeleteFolder(folder),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(
                        Icons.more_horiz,
                        size: 18,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    folder.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    folder.pdfCount == 0
                        ? 'فارغ'
                        : '${folder.pdfCount} كتاب PDF',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPdfTile(ArchivedPdf pdf) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
        onTap: () => _openPdf(pdf),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFECACA)),
          ),
          child: const Icon(
            Icons.picture_as_pdf_rounded,
            color: Color(0xFFDC2626),
            size: 24,
          ),
        ),
        title: Text(
          pdf.displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13.8,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            [
              pdf.formattedSize,
              _dateFormat.format(pdf.modifiedAt),
              if (_searchQuery.trim().isNotEmpty &&
                  pdf.folderRelativePath.isNotEmpty)
                pdf.folderRelativePath,
            ].join('  •  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            switch (value) {
              case 'open':
                _openPdf(pdf);
              case 'share':
                _sharePdf(pdf);
              case 'rename':
                _renamePdf(pdf);
              case 'move':
                _movePdf(pdf);
              case 'delete':
                _deletePdf(pdf);
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'open',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.visibility_outlined),
                title: Text('فتح'),
              ),
            ),
            PopupMenuItem(
              value: 'share',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.share_outlined),
                title: Text('مشاركة / حفظ نسخة'),
              ),
            ),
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
              value: 'move',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.drive_file_move_outlined),
                title: Text('نقل إلى مجلد'),
              ),
            ),
            PopupMenuItem(
              value: 'delete',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.delete_outline, color: Color(0xFFB91C1C)),
                title: Text(
                  'حذف',
                  style: TextStyle(color: Color(0xFFB91C1C)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final isSearching = _searchQuery.trim().isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSearching
                  ? Icons.search_off_rounded
                  : Icons.folder_open_outlined,
              size: 62,
              color: const Color(0xFF94A3B8),
            ),
            const SizedBox(height: 12),
            Text(
              isSearching
                  ? 'لا توجد كتب مطابقة للبحث'
                  : 'هذا المجلد فارغ حالياً',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isSearching
                  ? 'جرّب البحث برقم العدد أو كلمة من موضوع الكتاب.'
                  : 'اضغط زر "سكنر كتاب" بالأسفل لتصوير وحفظ أول كتاب رسمي بصيغة PDF.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ),
    );
  }
}
