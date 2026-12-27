import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/archive_storage_service.dart';
import 'services/gemini_ocr_service.dart';
import 'services/pdf_service.dart';
import 'services/settings_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KitabArchiveApp());
}

class KitabArchiveApp extends StatelessWidget {
  const KitabArchiveApp({
    super.key,
    this.storageService,
    this.settingsService,
    this.ocrService,
    this.pdfService,
  });

  final ArchiveStorageService? storageService;
  final SettingsService? settingsService;
  final GeminiOcrService? ocrService;
  final PdfService? pdfService;

  static const Color primaryColor = Color(0xFF0F4C5C);
  static const Color secondaryColor = Color(0xFF2A7B88);
  static const Color backgroundColor = Color(0xFFF4F6F8);
  static const Color surfaceBorderColor = Color(0xFFE2E8F0);

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryColor,
      primary: primaryColor,
      secondary: secondaryColor,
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
        scaffoldBackgroundColor: backgroundColor,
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
            side: const BorderSide(color: surfaceBorderColor),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: surfaceBorderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: surfaceBorderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: primaryColor, width: 1.5),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: primaryColor,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: primaryColor,
            minimumSize: const Size.fromHeight(46),
            side: const BorderSide(color: Color(0xFFCBD5E1)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: HomeScreen(
        storageService: storageService ?? ArchiveStorageService(),
        settingsService: settingsService ?? SettingsService(),
        ocrService: ocrService ?? GeminiOcrService(),
        pdfService: pdfService ?? const PdfService(),
      ),
    );
  }
}
