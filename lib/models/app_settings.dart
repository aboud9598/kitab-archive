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

/// Visual filter applied to scanned pages when generating the PDF.
enum ScanColorMode {
  original('original', 'الألوان الأصلية'),
  grayscale('grayscale', 'رمادي واضح (مستند)'),
  blackAndWhite('bw', 'أبيض وأسود عالي التباين');

  const ScanColorMode(this.storageKey, this.labelAr);

  final String storageKey;
  final String labelAr;

  static ScanColorMode fromStorageKey(String? key) {
    return ScanColorMode.values.firstWhere(
      (item) => item.storageKey == key,
      orElse: () => ScanColorMode.original,
    );
  }
}

/// User-configurable preferences for scanning, AI OCR, and folder archiving.
class AppSettings {
  const AppSettings({
    this.geminiApiKey = '',
    this.geminiModel = defaultModel,
    this.filenameTemplate = FilenameTemplate.numberDateSubject,
    this.normalizeArabicDigits = true,
    this.useYearMonthSubfolders = true,
    this.defaultFolder = 'كتب واردة',
    this.scanColorMode = ScanColorMode.original,
    this.maxPagesPerScan = 20,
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
    );
  }
}
