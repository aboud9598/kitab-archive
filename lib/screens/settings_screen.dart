import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../models/document_metadata.dart';
import '../services/app_lock_service.dart';
import '../services/archive_storage_service.dart';
import '../services/filename_formatter.dart';
import '../services/gemini_ocr_service.dart';
import '../services/settings_service.dart';
import 'lock_screen.dart';

/// Settings screen for Gemini API key, filename pattern, folders, scan filters, and privacy lock.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.initialSettings,
    required this.settingsService,
    required this.storageService,
    required this.ocrService,
    required this.appLockService,
  });

  final AppSettings initialSettings;
  final SettingsService settingsService;
  final ArchiveStorageService storageService;
  final GeminiOcrService ocrService;
  final AppLockService appLockService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _modelController;

  late FilenameTemplate _template;
  late bool _normalizeArabicDigits;
  late bool _useYearMonthSubfolders;
  late String _defaultFolder;
  late ScanColorMode _scanColorMode;
  late int _maxPages;
  late bool _appLockEnabled;
  late bool _useBiometrics;
  late bool _preventScreenshots;

  bool _hasPin = false;
  bool _biometricsSupported = false;

  List<String> _availableFolders = ArchiveStorageService.defaultTopFolders;
  bool _obscureApiKey = true;
  bool _isTesting = false;
  bool _isSaving = false;
  String? _testMessage;
  bool _testSucceeded = false;

  static const _sampleMeta = DocumentMetadata(
    issueNumber: '١٢٤/أ/٢٠٢٦',
    issueDate: '2026-12-26',
    subject: 'طلب تجهيز قرطاسية ومستلزمات',
  );

  @override
  void initState() {
    super.initState();
    final s = widget.initialSettings;
    _apiKeyController = TextEditingController(text: s.geminiApiKey);
    _modelController = TextEditingController(text: s.geminiModel);
    _template = s.filenameTemplate;
    _normalizeArabicDigits = s.normalizeArabicDigits;
    _useYearMonthSubfolders = s.useYearMonthSubfolders;
    _defaultFolder = s.defaultFolder;
    _scanColorMode = s.scanColorMode;
    _maxPages = s.maxPagesPerScan;
    _appLockEnabled = s.appLockEnabled;
    _useBiometrics = s.useBiometrics;
    _preventScreenshots = s.preventScreenshots;
    _loadExtras();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _loadExtras() async {
    final topFolders = await widget.storageService.listFolders();
    final hasPin = await widget.appLockService.hasPin();
    final bioOk = await widget.appLockService.canUseBiometrics();
    final names = topFolders.map((f) => f.relativePath).toList();
    if (!mounted) return;
    setState(() {
      _hasPin = hasPin;
      _biometricsSupported = bioOk;
      if (!hasPin) {
        _appLockEnabled = false;
      }
      if (names.isNotEmpty) {
        _availableFolders = names;
        if (!_availableFolders.contains(_defaultFolder)) {
          _defaultFolder = _availableFolders.first;
        }
      }
    });
  }

  Future<void> _toggleAppLock(bool enable) async {
    if (enable) {
      final created = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => LockScreen(
            appLockService: widget.appLockService,
            mode: LockScreenMode.setup,
          ),
        ),
      );
      if (created == true && mounted) {
        setState(() {
          _hasPin = true;
          _appLockEnabled = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تفعيل قفل التطبيق الخاص بنجاح.')),
        );
      }
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('إيقاف قفل التطبيق'),
          content: const Text('هل تريد تعطيل رمز الدخول وحذف رمز PIN الحالي؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تعطيل'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await widget.appLockService.clearPin();
        if (!mounted) return;
        setState(() {
          _hasPin = false;
          _appLockEnabled = false;
        });
      }
    }
  }

  Future<void> _changePin() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => LockScreen(
          appLockService: widget.appLockService,
          mode: LockScreenMode.setup,
        ),
      ),
    );
    if (created == true && mounted) {
      setState(() => _hasPin = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تحديث رمز PIN بنجاح.')),
      );
    }
  }

  Future<void> _testConnection() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _isTesting = true;
      _testMessage = null;
    });
    try {
      await widget.ocrService.testApiKey(
        apiKey: _apiKeyController.text,
        model: _modelController.text,
      );
      if (!mounted) return;
      setState(() {
        _testSucceeded = true;
        _testMessage = 'تم الاتصال بنجاح! مفتاح Gemini جاهز لقراءة الكتب.';
      });
    } on GeminiOcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testMessage = 'حدث خطأ أثناء الاختبار: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isTesting = false);
      }
    }
  }

  Future<void> _saveSettings() async {
    setState(() => _isSaving = true);
    final updated = AppSettings(
      geminiApiKey: _apiKeyController.text.trim(),
      geminiModel: _modelController.text.trim().isEmpty
          ? AppSettings.defaultModel
          : _modelController.text.trim(),
      filenameTemplate: _template,
      normalizeArabicDigits: _normalizeArabicDigits,
      useYearMonthSubfolders: _useYearMonthSubfolders,
      defaultFolder: _defaultFolder,
      scanColorMode: _scanColorMode,
      maxPagesPerScan: _maxPages,
      appLockEnabled: _appLockEnabled && _hasPin,
      useBiometrics: _useBiometrics,
      preventScreenshots: _preventScreenshots,
    );

    await widget.settingsService.save(updated);
    await widget.appLockService.setScreenPrivacy(updated.preventScreenshots);
    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context, updated);
  }

  @override
  Widget build(BuildContext context) {
    final previewFileName = FilenameFormatter.buildPdfFileName(
      _sampleMeta,
      template: _template,
      normalizeArabicDigits: _normalizeArabicDigits,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعدادات'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          const _SectionHeader(
            icon: Icons.lock_outline_rounded,
            title: 'الخصوصية وقفل التطبيق',
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _appLockEnabled,
                    onChanged: _toggleAppLock,
                    title: const Text(
                      'تفعيل قفل التطبيق (تطبيق خاص)',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _appLockEnabled
                          ? 'التطبيق محمي برمز PIN عند الفتح والعودة من الخلفية.'
                          : 'اضغط لتعيين رمز PIN وحماية كتبك الرسمية.',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (_appLockEnabled && _hasPin) ...[
                    const Divider(height: 16),
                    if (_biometricsSupported)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _useBiometrics,
                        onChanged: (val) =>
                            setState(() => _useBiometrics = val),
                        title: const Text(
                          'الفتح بالبصمة أو الوجه',
                          style: TextStyle(fontSize: 14),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _changePin,
                        icon: const Icon(Icons.password_rounded, size: 18),
                        label: const Text('تغيير رمز PIN'),
                      ),
                    ),
                  ],
                  const Divider(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _preventScreenshots,
                    onChanged: (val) {
                      setState(() => _preventScreenshots = val);
                      widget.appLockService.setScreenPrivacy(val);
                    },
                    title: const Text(
                      'حماية الشاشة وإخفاء التطبيق بالخلفية',
                      style: TextStyle(fontSize: 14),
                    ),
                    subtitle: const Text(
                      'يمنع لقطات الشاشة ويخفي محتوى الكتب في قائمة التطبيقات المفتوحة (Android).',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(
            icon: Icons.auto_awesome_outlined,
            title: 'الذكاء الاصطناعي (Gemini API)',
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _apiKeyController,
                    obscureText: _obscureApiKey,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: 'مفتاح Gemini API',
                      hintText: 'AIza...',
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureApiKey = !_obscureApiKey),
                        icon: Icon(
                          _obscureApiKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'يمكنك الحصول على مفتاح مجاني من موقع Google AI Studio (aistudio.google.com). يُحفظ المفتاح بأمان داخل الجهاز فقط.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _modelController,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'اسم الموديل',
                      hintText: AppSettings.defaultModel,
                      prefixIcon: Icon(Icons.memory_outlined),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        label: const Text('gemini-2.5-flash (موصى به)'),
                        onPressed: () => setState(
                          () => _modelController.text = 'gemini-2.5-flash',
                        ),
                      ),
                      ActionChip(
                        label: const Text('gemini-2.5-pro'),
                        onPressed: () => setState(
                          () => _modelController.text = 'gemini-2.5-pro',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _isTesting ? null : _testConnection,
                    icon: _isTesting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering_outlined),
                    label: Text(
                      _isTesting ? 'جارٍ اختبار الاتصال...' : 'اختبار المفتاح',
                    ),
                  ),
                  if (_testMessage != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _testSucceeded
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _testSucceeded
                              ? const Color(0xFF6EE7B7)
                              : const Color(0xFFFCA5A5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _testSucceeded
                                ? Icons.check_circle_outline
                                : Icons.error_outline,
                            size: 18,
                            color: _testSucceeded
                                ? const Color(0xFF047857)
                                : const Color(0xFFB91C1C),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _testMessage!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: _testSucceeded
                                    ? const Color(0xFF065F46)
                                    : const Color(0xFF991B1B),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(
            icon: Icons.drive_file_rename_outline,
            title: 'تسمية ملفات PDF',
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<FilenameTemplate>(
                    initialValue: _template,
                    decoration: const InputDecoration(
                      labelText: 'ترتيب اسم الملف',
                    ),
                    items: FilenameTemplate.values
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(t.labelAr),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _template = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F9FF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBAE6FD)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'مثال للاسم الناتج:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0369A1),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          previewFileName,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _normalizeArabicDigits,
                    onChanged: (val) =>
                        setState(() => _normalizeArabicDigits = val),
                    title: const Text(
                      'تحويل الأرقام العربية (١٢٣) إلى (123)',
                      style: TextStyle(fontSize: 14),
                    ),
                    subtitle: const Text(
                      'مفضّل لسهولة البحث والفرز على الكمبيوتر والموبايل.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionHeader(
            icon: Icons.folder_outlined,
            title: 'المجلدات وجودة المسح',
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _availableFolders.contains(_defaultFolder)
                        ? _defaultFolder
                        : _availableFolders.first,
                    decoration: const InputDecoration(
                      labelText: 'المجلد الافتراضي للحفظ',
                    ),
                    items: _availableFolders
                        .map(
                          (folder) => DropdownMenuItem(
                            value: folder,
                            child: Text(folder),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _defaultFolder = val);
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _useYearMonthSubfolders,
                    onChanged: (val) =>
                        setState(() => _useYearMonthSubfolders = val),
                    title: const Text(
                      'ترتيب تلقائي حسب السنة / الشهر',
                      style: TextStyle(fontSize: 14),
                    ),
                    subtitle: Text(
                      _useYearMonthSubfolders
                          ? 'مثال: $_defaultFolder/2026/12/'
                          : 'يحفظ مباشرة داخل $_defaultFolder/',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<ScanColorMode>(
                    initialValue: _scanColorMode,
                    decoration: const InputDecoration(
                      labelText: 'فلتر تحسين الصور الافتراضي',
                    ),
                    items: ScanColorMode.values
                        .map(
                          (mode) => DropdownMenuItem(
                            value: mode,
                            child: Text('${mode.labelAr} — ${mode.descriptionAr}'),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _scanColorMode = val);
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'الحد الأقصى لصفحات المسح الواحد',
                        style: TextStyle(fontSize: 14),
                      ),
                      Text(
                        '$_maxPages صفحة',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F4C5C),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _maxPages.toDouble(),
                    min: 5,
                    max: 50,
                    divisions: 9,
                    label: '$_maxPages',
                    onChanged: (val) =>
                        setState(() => _maxPages = val.round()),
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
            onPressed: _isSaving ? null : _saveSettings,
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ الإعدادات'),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 4),
      child: Row(
        children: [
          Icon(icon, size: 19, color: const Color(0xFF0F4C5C)),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }
}
