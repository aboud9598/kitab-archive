import 'package:material_ui/material_ui.dart';

import 'models/app_settings.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'services/app_lock_service.dart';
import 'services/archive_storage_service.dart';
import 'services/gemini_ocr_service.dart';
import 'services/pdf_service.dart';
import 'services/settings_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KitabArchiveApp());
}

class KitabArchiveApp extends StatefulWidget {
  const KitabArchiveApp({
    super.key,
    this.storageService,
    this.settingsService,
    this.ocrService,
    this.pdfService,
    this.appLockService,
  });

  final ArchiveStorageService? storageService;
  final SettingsService? settingsService;
  final GeminiOcrService? ocrService;
  final PdfService? pdfService;
  final AppLockService? appLockService;

  static const Color primaryColor = Color(0xFF0F4C5C);
  static const Color secondaryColor = Color(0xFF2A7B88);
  static const Color backgroundColor = Color(0xFFF4F6F8);
  static const Color surfaceBorderColor = Color(0xFFE2E8F0);

  @override
  State<KitabArchiveApp> createState() => _KitabArchiveAppState();
}

class _KitabArchiveAppState extends State<KitabArchiveApp>
    with WidgetsBindingObserver {
  late final ArchiveStorageService _storageService;
  late final SettingsService _settingsService;
  late final GeminiOcrService _ocrService;
  late final PdfService _pdfService;
  late final AppLockService _appLockService;

  AppSettings _settings = const AppSettings();
  bool _privacyReady = false;
  bool _isLocked = false;
  bool _hasPin = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _storageService = widget.storageService ?? ArchiveStorageService();
    _settingsService = widget.settingsService ?? SettingsService();
    _ocrService = widget.ocrService ?? GeminiOcrService();
    _pdfService = widget.pdfService ?? const PdfService();
    _appLockService = widget.appLockService ?? AppLockService();
    _loadInitialPrivacy();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadInitialPrivacy() async {
    final settings = await _settingsService.load();
    final hasPin = await _appLockService.hasPin();
    await _appLockService.setScreenPrivacy(settings.preventScreenshots);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _hasPin = hasPin;
      _isLocked = settings.appLockEnabled && hasPin;
      _privacyReady = true;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (_settings.appLockEnabled &&
          _hasPin &&
          !AppLockService.suppressNextResumeLock) {
        if (mounted && !_isLocked) {
          setState(() => _isLocked = true);
        }
      }
    } else if (state == AppLifecycleState.resumed) {
      if (AppLockService.suppressNextResumeLock) {
        // Clear the guard right after returning from camera/gallery/share sheet.
        Future.delayed(const Duration(milliseconds: 500), () {
          AppLockService.suppressNextResumeLock = false;
        });
      }
    }
  }

  void _handleSettingsUpdated(AppSettings updated, bool hasPin) {
    _appLockService.setScreenPrivacy(updated.preventScreenshots);
    setState(() {
      _settings = updated;
      _hasPin = hasPin;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: KitabArchiveApp.primaryColor,
      primary: KitabArchiveApp.primaryColor,
      secondary: KitabArchiveApp.secondaryColor,
      surface: Colors.white,
    );

    return MaterialApp(
      title: 'أرشيف الكتب',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [
        Locale('ar'),
        Locale('en'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: KitabArchiveApp.backgroundColor,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF0F172A),
          elevation: 0,
          scrolledUnderElevation: 1,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: KitabArchiveApp.surfaceBorderColor),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide:
                const BorderSide(color: KitabArchiveApp.surfaceBorderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide:
                const BorderSide(color: KitabArchiveApp.surfaceBorderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(
              color: KitabArchiveApp.primaryColor,
              width: 1.5,
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: KitabArchiveApp.primaryColor,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: KitabArchiveApp.primaryColor,
            minimumSize: const Size.fromHeight(46),
            side: const BorderSide(color: Color(0xFFCBD5E1)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: !_privacyReady
          ? const Scaffold(
              backgroundColor: Color(0xFF0B3540),
              body: Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            )
          : _isLocked
              ? LockScreen(
                  appLockService: _appLockService,
                  allowBiometrics: _settings.useBiometrics,
                  onUnlocked: () => setState(() => _isLocked = false),
                )
              : HomeScreen(
                  storageService: _storageService,
                  settingsService: _settingsService,
                  ocrService: _ocrService,
                  pdfService: _pdfService,
                  appLockService: _appLockService,
                  onSettingsChanged: _handleSettingsUpdated,
                ),
    );
  }
}
