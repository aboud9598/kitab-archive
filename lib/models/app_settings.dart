/// Available filename patterns for archived PDF documents.
enum FilenameTemplate {
  numberDateSubject('number_date_subject', 'العدد - التاريخ - الموضوع'),
  dateNumberSubject('date_number_subject', 'التاريخ - العدد - الموضوع'),
  subjectNumberDate('subject_number_date', 'الموضوع - العدد - التاريخ');

  const FilenameTemplate(this.storageKey, this.labelAr);

  final String storageKey;
  final String labelAr;

  static FilenameTemplate fromStorageKey(String? key) {
    return FilenameTemplate.values.firstWhere(
      (item) => item.storageKey == key,
      orElse: () => FilenameTemplate.numberDateSubject,
    );
  }
}

/// Visual filter applied to scanned pages for preview and PDF export.
enum ScanColorMode {
  original('original', 'الأصلية', 'الصورة كما التُقطت بعد القص'),
  enhancedColor(
    'enhanced_color',
    'ألوان محسّنة',
    'تبييض الورقة وإبراز النص والختوم',
  ),
  grayscale('grayscale', 'رمادي واضح', 'إزالة الظلال وتحسين وضوح النص'),
  blackAndWhite(
    'bw',
    'أبيض وأسود',
    'تباين عالٍ يشبه جهاز الاستنساخ',
  );

  const ScanColorMode(this.storageKey, this.labelAr, this.descriptionAr);

  final String storageKey;
  final String labelAr;
  final String descriptionAr;

  static ScanColorMode fromStorageKey(String? key) {
    return ScanColorMode.values.firstWhere(
      (item) => item.storageKey == key,
      orElse: () => ScanColorMode.enhancedColor,
    );
  }
}

/// User-configurable preferences for scanning, AI OCR, archiving, and privacy.
class AppSettings {
  const AppSettings({
    this.geminiApiKey = '',
    this.geminiModel = defaultModel,
    this.filenameTemplate = FilenameTemplate.subjectNumberDate,
    this.normalizeArabicDigits = true,
    this.useYearMonthSubfolders = true,
    this.defaultFolder = 'كتب واردة',
    this.scanColorMode = ScanColorMode.enhancedColor,
    this.maxPagesPerScan = 20,
    this.appLockEnabled = false,
    this.useBiometrics = true,
    this.preventScreenshots = true,
  });

  static const String defaultModel = 'gemini-2.5-flash';

  final String geminiApiKey;
  final String geminiModel;
  final FilenameTemplate filenameTemplate;
  final bool normalizeArabicDigits;
  final bool useYearMonthSubfolders;
  final String defaultFolder;
  final ScanColorMode scanColorMode;
  final int maxPagesPerScan;
  final bool appLockEnabled;
  final bool useBiometrics;
  final bool preventScreenshots;

  bool get hasApiKey => geminiApiKey.trim().isNotEmpty;

  AppSettings copyWith({
    String? geminiApiKey,
    String? geminiModel,
    FilenameTemplate? filenameTemplate,
    bool? normalizeArabicDigits,
    bool? useYearMonthSubfolders,
    String? defaultFolder,
    ScanColorMode? scanColorMode,
    int? maxPagesPerScan,
    bool? appLockEnabled,
    bool? useBiometrics,
    bool? preventScreenshots,
  }) {
    return AppSettings(
      geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      geminiModel: geminiModel ?? this.geminiModel,
      filenameTemplate: filenameTemplate ?? this.filenameTemplate,
      normalizeArabicDigits:
          normalizeArabicDigits ?? this.normalizeArabicDigits,
      useYearMonthSubfolders:
          useYearMonthSubfolders ?? this.useYearMonthSubfolders,
      defaultFolder: defaultFolder ?? this.defaultFolder,
      scanColorMode: scanColorMode ?? this.scanColorMode,
      maxPagesPerScan: maxPagesPerScan ?? this.maxPagesPerScan,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      useBiometrics: useBiometrics ?? this.useBiometrics,
      preventScreenshots: preventScreenshots ?? this.preventScreenshots,
    );
  }
}
