import 'dart:typed_data';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../services/app_lock_service.dart';
import '../services/image_enhancement_service.dart';
import '../services/scanner_helper.dart';

/// Result returned from [PagePreviewScreen] back to the review or home screen.
class PagePreviewResult {
  const PagePreviewResult({
    required this.pagePaths,
    required this.pageQuarterTurns,
    required this.colorMode,
  });

  final List<String> pagePaths;
  final List<int> pageQuarterTurns;
  final ScanColorMode colorMode;
}

/// Full-screen interactive preview mode to inspect cropped & filtered scans,
/// compare before/after, rotate pages, switch filters live, and add attachments (أوليات).
class PagePreviewScreen extends StatefulWidget {
  const PagePreviewScreen({
    super.key,
    required this.initialPagePaths,
    required this.initialColorMode,
    this.initialQuarterTurns,
    this.initialIndex = 0,
    this.maxPages = 20,
    this.enhancementService = const ImageEnhancementService(),
    this.confirmButtonLabel = 'متابعة للحفظ',
  });

  final List<String> initialPagePaths;
  final ScanColorMode initialColorMode;
  final List<int>? initialQuarterTurns;
  final int initialIndex;
  final int maxPages;
  final ImageEnhancementService enhancementService;
  final String confirmButtonLabel;

  @override
  State<PagePreviewScreen> createState() => _PagePreviewScreenState();
}

class _PagePreviewScreenState extends State<PagePreviewScreen> {
  late List<String> _pagePaths;
  late List<int> _quarterTurns;
  late ScanColorMode _colorMode;
  late int _currentIndex;
  late final PageController _pageController;
  final ImagePicker _imagePicker = ImagePicker();

  bool _showOriginalComparison = false;
  final Map<String, Uint8List> _cache = {};
  final Set<String> _loadingKeys = {};

  @override
  void initState() {
    super.initState();
    _pagePaths = List<String>.from(widget.initialPagePaths);
    _quarterTurns = widget.initialQuarterTurns != null &&
            widget.initialQuarterTurns!.length == _pagePaths.length
        ? List<int>.from(widget.initialQuarterTurns!)
        : List<int>.filled(_pagePaths.length, 0);
    _colorMode = widget.initialColorMode;
    _currentIndex = widget.initialIndex.clamp(
      0,
      (_pagePaths.isEmpty ? 0 : _pagePaths.length - 1),
    );
    _pageController = PageController(initialPage: _currentIndex);
    _ensureRendered(_currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  String _cacheKey(int index, ScanColorMode mode) =>
      '${_pagePaths[index]}|${mode.storageKey}|${_quarterTurns[index]}';

  ScanColorMode get _effectiveMode =>
      _showOriginalComparison ? ScanColorMode.original : _colorMode;

  Future<void> _ensureRendered(int index) async {
    if (index < 0 || index >= _pagePaths.length) return;
    final mode = _effectiveMode;
    final key = _cacheKey(index, mode);
    if (_cache.containsKey(key) || _loadingKeys.contains(key)) return;

    setState(() => _loadingKeys.add(key));
    try {
      final bytes = await widget.enhancementService.renderPreviewBytes(
        imagePath: _pagePaths[index],
        colorMode: mode,
        quarterTurns: _quarterTurns[index],
      );
      if (!mounted) return;
      setState(() {
        _cache[key] = bytes;
        _loadingKeys.remove(key);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingKeys.remove(key));
    }
  }

  void _selectColorMode(ScanColorMode mode) {
    setState(() {
      _showOriginalComparison = false;
      _colorMode = mode;
    });
    _ensureRendered(_currentIndex);
  }

  void _rotateCurrentPage() {
    if (_pagePaths.isEmpty) return;
    setState(() {
      _quarterTurns[_currentIndex] = (_quarterTurns[_currentIndex] + 1) % 4;
    });
    _ensureRendered(_currentIndex);
  }

  void _deleteCurrentPage() {
    if (_pagePaths.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب الإبقاء على صفحة واحدة على الأقل.')),
      );
      return;
    }
    setState(() {
      _pagePaths.removeAt(_currentIndex);
      _quarterTurns.removeAt(_currentIndex);
      if (_currentIndex >= _pagePaths.length) {
        _currentIndex = _pagePaths.length - 1;
      }
      _pageController.jumpToPage(_currentIndex);
    });
    _ensureRendered(_currentIndex);
  }

  Future<void> _addAttachmentPages() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'إضافة أوليات (صفحة ${_pagePaths.length + 1})',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: const Text('التقاط تلقائي مع تشذيب الحواف والقص'),
            ),
            ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFE0F2FE),
                child: Icon(Icons.camera_alt_outlined, color: Color(0xFF0F4C5C)),
              ),
              title: const Text('تصوير بالكاميرا (سكنر تلقائي)'),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFECFDF5),
                child: Icon(Icons.crop_outlined, color: Color(0xFF047857)),
              ),
              title: const Text('استيراد من المعرض مع قص'),
              onTap: () => Navigator.pop(context, 'scanner_gallery'),
            ),
            ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFF1F5F9),
                child: Icon(Icons.photo_library_outlined,
                    color: Color(0xFF334155)),
              ),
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
      final remaining = (widget.maxPages - _pagePaths.length).clamp(1, 50);
      List<String> added = [];
      AppLockService.suppressNextResumeLock = true;
      if (choice == 'camera') {
        added = await ScannerHelper.scanPages(
          maxPages: remaining,
          source: ScannerSource.camera,
        );
      } else if (choice == 'scanner_gallery') {
        added = await ScannerHelper.scanPages(
          maxPages: remaining,
          source: ScannerSource.gallery,
        );
      } else if (choice == 'gallery') {
        final files = await _imagePicker.pickMultiImage(imageQuality: 95);
        added = files.map((f) => f.path).toList();
      }
      if (added.isNotEmpty && mounted) {
        final targetIndex = _pagePaths.length;
        setState(() {
          _pagePaths.addAll(added);
          _quarterTurns.addAll(List<int>.filled(added.length, 0));
          _currentIndex = targetIndex;
        });
        _pageController.animateToPage(
          targetIndex,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
        _ensureRendered(targetIndex);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إضافة الصفحة: $e')),
      );
    }
  }

  void _confirmAndReturn() {
    Navigator.pop(
      context,
      PagePreviewResult(
        pagePaths: _pagePaths,
        pageQuarterTurns: _quarterTurns,
        colorMode: _colorMode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pageRoleLabel = _currentIndex == 0
        ? 'الكتاب الرئيسي'
        : 'الأوليات - صفحة ${_currentIndex + 1}';

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'معاينة بعد القص والفلتر',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            Text(
              '${_currentIndex + 1} / ${_pagePaths.length}  •  $pageRoleLabel',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.72),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _showOriginalComparison
                ? 'عرض بعد الفلتر'
                : 'مقارنة بالصورة الأصلية',
            onPressed: () {
              setState(
                () => _showOriginalComparison = !_showOriginalComparison,
              );
              _ensureRendered(_currentIndex);
            },
            icon: Icon(
              _showOriginalComparison
                  ? Icons.auto_fix_high_rounded
                  : Icons.compare_rounded,
              color: _showOriginalComparison
                  ? const Color(0xFFFBBF24)
                  : Colors.white,
            ),
          ),
          IconButton(
            tooltip: 'تدوير 90°',
            onPressed: _rotateCurrentPage,
            icon: const Icon(Icons.rotate_right_rounded),
          ),
          IconButton(
            tooltip: 'حذف الصفحة',
            onPressed: _deleteCurrentPage,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          // Zoomable PageView
          PageView.builder(
            controller: _pageController,
            itemCount: _pagePaths.length,
            onPageChanged: (index) {
              setState(() => _currentIndex = index);
              _ensureRendered(index);
            },
            itemBuilder: (context, index) {
              final key = _cacheKey(index, _effectiveMode);
              final bytes = _cache[key];
              final isLoading = _loadingKeys.contains(key) || bytes == null;

              return Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: isLoading
                      ? const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: Colors.white),
                            SizedBox(height: 12),
                            Text(
                              'جارٍ تحسين جودة الصورة...',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ],
                        )
                      : InteractiveViewer(
                          minScale: 1.0,
                          maxScale: 4.5,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(
                              bytes,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                ),
              );
            },
          ),

          // Original vs Enhanced status pill
          if (_showOriginalComparison)
            Positioned(
              top: 12,
              right: 0,
              left: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB45309).withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'قبل الفلتر (الأصلية بعد القص)',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),

          // Side floating icon button for adding 2nd / 3rd attachment pages (الأوليات)
          Positioned(
            left: 14,
            bottom: 22,
            child: Tooltip(
              message: 'إضافة أوليات (صفحة إضافية)',
              child: Material(
                color: const Color(0xFF0F766E),
                elevation: 6,
                borderRadius: BorderRadius.circular(28),
                child: InkWell(
                  borderRadius: BorderRadius.circular(28),
                  onTap: _addAttachmentPages,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.note_add_outlined,
                          color: Colors.white,
                          size: 24,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '+ أوليات',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: const BoxDecoration(
            color: Color(0xFF1E293B),
            border: Border(top: BorderSide(color: Color(0xFF334155))),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Filter selector bar
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: ScanColorMode.values.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final mode = ScanColorMode.values[idx];
                    final selected =
                        !_showOriginalComparison && _colorMode == mode;
                    return ChoiceChip(
                      selected: selected,
                      onSelected: (_) => _selectColorMode(mode),
                      label: Text(mode.labelAr),
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : const Color(0xFFCBD5E1),
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 12.5,
                      ),
                      backgroundColor: const Color(0xFF0F172A),
                      selectedColor: const Color(0xFF0F766E),
                      side: BorderSide(
                        color: selected
                            ? const Color(0xFF14B8A6)
                            : const Color(0xFF475569),
                      ),
                      showCheckmark: false,
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _confirmAndReturn,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                ),
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(widget.confirmButtonLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
