import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitab_archive/main.dart';
import 'package:kitab_archive/models/app_settings.dart';
import 'package:kitab_archive/models/archive_entry.dart';
import 'package:kitab_archive/services/archive_storage_service.dart';
import 'package:kitab_archive/services/settings_service.dart';

class _FakeSettingsService extends SettingsService {
  @override
  Future<AppSettings> load() async => const AppSettings(geminiApiKey: 'test');

  @override
  Future<void> save(AppSettings settings) async {}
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
}
