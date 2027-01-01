import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kitab_archive/models/app_settings.dart';
import 'package:kitab_archive/models/document_metadata.dart';
import 'package:kitab_archive/services/app_lock_service.dart';
import 'package:kitab_archive/services/archive_storage_service.dart';
import 'package:kitab_archive/services/filename_formatter.dart';
import 'package:kitab_archive/services/gemini_ocr_service.dart';
import 'package:kitab_archive/services/image_enhancement_service.dart';
import 'package:kitab_archive/services/pdf_service.dart';
import 'package:path/path.dart' as p;

void main() {
  group('FilenameFormatter', () {
    test('normalizes Eastern Arabic-Indic and Persian digits', () {
      expect(FilenameFormatter.normalizeDigits('١٢٣٤٥٦٧٨٩٠'), '1234567890');
      expect(FilenameFormatter.normalizeDigits('۱۲۳۴۵۶۷۸۹۰'), '1234567890');
      expect(FilenameFormatter.normalizeDigits('م/أ/٤٥٢'), 'م/أ/452');
    });

    test('normalizes common Arabic and Iraqi date formats to YYYY-MM-DD', () {
      expect(FilenameFormatter.normalizeDate('26/12/2026'), '2026-12-26');
      expect(FilenameFormatter.normalizeDate('٢٦/١٢/٢٠٢٦'), '2026-12-26');
      expect(FilenameFormatter.normalizeDate('2026/1/5'), '2026-01-05');
      expect(FilenameFormatter.normalizeDate('2026-12-26'), '2026-12-26');
    });

    test('builds safe PDF filenames across all templates', () {
      const meta = DocumentMetadata(
        issueNumber: '١٢٤/أ/٢٠٢٦',
        issueDate: '26/12/2026',
        subject: 'طلب: تجهيز قرطاسية؟ / عاجل*',
      );

      expect(
        FilenameFormatter.buildPdfFileName(
          meta,
          template: FilenameTemplate.numberDateSubject,
          normalizeArabicDigits: true,
        ),
        '124-أ-2026 - 2026-12-26 - طلب تجهيز قرطاسية عاجل.pdf',
      );

      expect(
        FilenameFormatter.buildPdfFileName(
          meta,
          template: FilenameTemplate.dateNumberSubject,
          normalizeArabicDigits: true,
        ),
        '2026-12-26 - 124-أ-2026 - طلب تجهيز قرطاسية عاجل.pdf',
      );

      expect(
        FilenameFormatter.buildPdfFileName(
          meta,
          template: FilenameTemplate.subjectNumberDate,
          normalizeArabicDigits: false,
        ),
        'طلب تجهيز قرطاسية عاجل - ١٢٤-أ-٢٠٢٦ - 2026-12-26.pdf',
      );
    });

    test('falls back cleanly when all metadata fields are empty', () {
      final name = FilenameFormatter.buildPdfFileName(
        const DocumentMetadata.empty(),
        fallbackTimestamp: DateTime(2026, 12, 26, 9, 5),
      );
      expect(name, 'كتاب_2026-12-26_0905.pdf');
    });

    test('ensureUniqueFile appends counter when file already exists', () async {
      final tmp = await Directory.systemTemp.createTemp('kitab_unique_');
      try {
        final first = File(p.join(tmp.path, 'book.pdf'));
        await first.writeAsBytes([1, 2, 3]);

        final second = await FilenameFormatter.ensureUniqueFile(tmp, 'book.pdf');
        expect(p.basename(second.path), 'book (2).pdf');
        await second.writeAsBytes([1, 2, 3]);

        final third = await FilenameFormatter.ensureUniqueFile(tmp, 'book.pdf');
        expect(p.basename(third.path), 'book (3).pdf');
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('GeminiOcrService.parseExtractionJson', () {
    test('parses clean JSON response', () {
      const raw =
          '{"issue_number":"450/م","issue_date":"2026-12-26","subject":"موافقة مبدئية","sender":"وزارة التعليم"}';
      final meta = GeminiOcrService.parseExtractionJson(raw);
      expect(meta.issueNumber, '450/م');
      expect(meta.issueDate, '2026-12-26');
      expect(meta.subject, 'موافقة مبدئية');
      expect(meta.sender, 'وزارة التعليم');
    });

    test('parses JSON wrapped in markdown fences', () {
      const raw = '''
```json
{
  "issue_number": "١٢٣",
  "issue_date": "٢٦/١٢/٢٠٢٦",
  "subject": "إيفاد موظفين"
}
```
''';
      final meta = GeminiOcrService.parseExtractionJson(raw);
      expect(meta.issueNumber, '١٢٣');
      expect(meta.issueDate, '٢٦/١٢/٢٠٢٦');
      expect(meta.subject, 'إيفاد موظفين');
    });

    test('throws GeminiOcrException on invalid non-JSON text', () {
      expect(
        () => GeminiOcrService.parseExtractionJson('no json here'),
        throwsA(isA<GeminiOcrException>()),
      );
    });
  });

  group('ArchiveStorageService & PdfService', () {
    test('initializes default folders, saves PDF, searches, renames, moves, and deletes',
        () async {
      final tmp = await Directory.systemTemp.createTemp('kitab_archive_');
      try {
        final storage = ArchiveStorageService(rootDirOverride: tmp);
        final folders = await storage.listFolders();
        expect(
          folders.map((f) => f.name).toSet(),
          ArchiveStorageService.defaultTopFolders.toSet(),
        );

        // Create a synthetic scanned image
        final image = img.Image(width: 240, height: 320);
        img.fill(image, color: img.ColorRgb8(248, 248, 248));
        img.fillRect(
          image,
          x1: 20,
          y1: 20,
          x2: 220,
          y2: 40,
          color: img.ColorRgb8(20, 20, 20),
        );
        final imgFile = File(p.join(tmp.path, 'scan_page.jpg'));
        await imgFile.writeAsBytes(Uint8List.fromList(img.encodeJpg(image)));

        const meta = DocumentMetadata(
          issueNumber: '77/2026',
          issueDate: '2026-12-26',
          subject: 'تعميم إداري',
        );

        final destDir = await storage.prepareDestinationDirectory(
          baseFolderRelativePath: 'كتب واردة',
          useYearMonthSubfolders: true,
          issueDate: meta.issueDate,
        );
        expect(destDir.path.endsWith('كتب واردة/2026/12'), isTrue);

        final fileName = FilenameFormatter.buildPdfFileName(meta);
        final outputFile =
            await FilenameFormatter.ensureUniqueFile(destDir, fileName);

        const pdfService = PdfService();
        final saved = await pdfService.savePdfToFile(
          imagePaths: [imgFile.path],
          metadata: meta,
          outputFile: outputFile,
          colorMode: ScanColorMode.enhancedColor,
          pageQuarterTurns: const [1],
        );

        final bytes = await saved.readAsBytes();
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');

        // Search with Arabic-Indic digits matches Western-digit filename
        final found = await storage.searchPdfs('٧٧');
        expect(found.length, 1);
        expect(found.first.fileName, 'تعميم إداري - 77-2026 - 2026-12-26.pdf');

        // Rename
        final renamed = await storage.renamePdf(found.first, 'كتاب معدل');
        expect(p.basename(renamed.path), 'كتاب معدل.pdf');

        // Move
        final updatedResults = await storage.searchPdfs('معدل');
        final moved = await storage.movePdf(updatedResults.first, 'عام');
        expect(moved.parent.path.endsWith('عام'), isTrue);

        // Delete
        final movedResults = await storage.searchPdfs('معدل');
        await storage.deletePdf(movedResults.first);
        expect(await storage.totalPdfCount(), 0);
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('ImageEnhancementService', () {
    test('processes enhancedColor, grayscale, blackAndWhite, and rotates 90 degrees',
        () async {
      final tmp = await Directory.systemTemp.createTemp('kitab_enhance_');
      try {
        final image = img.Image(width: 120, height: 200);
        img.fill(image, color: img.ColorRgb8(230, 225, 215));
        img.fillRect(
          image,
          x1: 15,
          y1: 25,
          x2: 105,
          y2: 45,
          color: img.ColorRgb8(30, 30, 35),
        );
        final file = File(p.join(tmp.path, 'page.jpg'));
        await file.writeAsBytes(Uint8List.fromList(img.encodeJpg(image)));

        const enhancer = ImageEnhancementService();
        for (final mode in ScanColorMode.values) {
          final processed = await enhancer.processForPdf(
            imagePath: file.path,
            colorMode: mode,
            quarterTurns: 1,
          );
          expect(processed.bytes, isNotEmpty);
          expect(processed.isLandscape, isTrue);
          expect(processed.width, 200);
          expect(processed.height, 120);
        }
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('AppLockService.hashPin', () {
    test('produces deterministic salted SHA-256 digests', () {
      final h1 = AppLockService.hashPin('1234', 'saltA');
      final h2 = AppLockService.hashPin('1234', 'saltA');
      final h3 = AppLockService.hashPin('1234', 'saltB');
      final h4 = AppLockService.hashPin('5678', 'saltA');

      expect(h1, equals(h2));
      expect(h1, isNot(equals(h3)));
      expect(h1, isNot(equals(h4)));
      expect(h1.length, 64);
    });
  });
}
