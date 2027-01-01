import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitab_archive/main.dart';
import 'package:kitab_archive/models/app_settings.dart';
import 'package:kitab_archive/models/archive_entry.dart';
import 'package:kitab_archive/services/app_lock_service.dart';
import 'package:kitab_archive/services/archive_storage_service.dart';
import 'package:kitab_archive/services/settings_service.dart';

class _FakeSettingsService extends SettingsService {
  _FakeSettingsService({this.locked = false});

  final bool locked;

  @override
  Future<AppSettings> load() async => AppSettings(
        geminiApiKey: 'test',
        appLockEnabled: locked,
        preventScreenshots: false,
      );

  @override
  Future<void> save(AppSettings settings) async {}
}

class _FakeAppLockService extends AppLockService {
  _FakeAppLockService({this.pinSet = false});

  final bool pinSet;

  @override
  Future<bool> hasPin() async => pinSet;

  @override
  Future<bool> canUseBiometrics() async => false;

  @override
  Future<void> setScreenPrivacy(bool enabled) async {}
}

class _InMemoryStorageService extends ArchiveStorageService {
  _InMemoryStorageService(this._root);

  final Directory _root;

  @override
  Future<Directory> getRootDirectory() async => _root;

  @override
  Future<int> totalPdfCount() async => 0;

  @override
  Future<List<ArchiveFolder>> listFolders({String relativePath = ''}) async {
    return [
      for (final name in ArchiveStorageService.defaultTopFolders)
        ArchiveFolder(
          name: name,
          relativePath: name,
          directory: Directory('${_root.path}/$name'),
          pdfCount: 0,
          subfolderCount: 0,
        ),
    ];
  }

  @override
  Future<List<ArchivedPdf>> listPdfs({String relativePath = ''}) async => [];
}

void main() {
  testWidgets(
    'KitabArchiveApp renders Arabic RTL home screen and default folders',
    (tester) async {
      await tester.pumpWidget(
        KitabArchiveApp(
          storageService: _InMemoryStorageService(Directory.systemTemp),
          settingsService: _FakeSettingsService(),
          appLockService: _FakeAppLockService(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('أرشيف الكتب'), findsOneWidget);
      expect(find.text('سكنر كتاب'), findsOneWidget);
      expect(find.text('كتب واردة'), findsOneWidget);
      expect(find.text('كتب صادرة'), findsOneWidget);
      expect(find.text('عام'), findsOneWidget);
    },
  );

  testWidgets(
    'KitabArchiveApp shows private PIN lock screen when appLockEnabled and PIN is set',
    (tester) async {
      await tester.pumpWidget(
        KitabArchiveApp(
          storageService: _InMemoryStorageService(Directory.systemTemp),
          settingsService: _FakeSettingsService(locked: true),
          appLockService: _FakeAppLockService(pinSet: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('أرشيف الكتب الخاص'), findsOneWidget);
      expect(find.text('أدخل رمز الدخول لفتح التطبيق'), findsOneWidget);
    },
  );
}
