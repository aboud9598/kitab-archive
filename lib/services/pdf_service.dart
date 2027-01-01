import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/app_settings.dart';
import '../models/document_metadata.dart';
import 'image_enhancement_service.dart';

/// Builds compact, high-clarity multi-page PDFs from scanned images with embedded metadata.
class PdfService {
  const PdfService({
    this.enhancementService = const ImageEnhancementService(),
  });

  final ImageEnhancementService enhancementService;

  /// Encodes [imagePaths] into a PDF document with A4 sizing, filters, and optional rotations.
  Future<Uint8List> buildPdfBytes({
    required List<String> imagePaths,
    required DocumentMetadata metadata,
    ScanColorMode colorMode = ScanColorMode.enhancedColor,
    List<int>? pageQuarterTurns,
  }) async {
    if (imagePaths.isEmpty) {
      throw ArgumentError('At least one page image is required to build a PDF.');
    }

    final processedPages = <ProcessedPageImage>[];
    for (var i = 0; i < imagePaths.length; i++) {
      final turns =
          (pageQuarterTurns != null && i < pageQuarterTurns.length)
              ? pageQuarterTurns[i]
              : 0;
      final page = await enhancementService.processForPdf(
        imagePath: imagePaths[i],
        colorMode: colorMode,
        quarterTurns: turns,
      );
      processedPages.add(page);
    }

    final doc = pw.Document(
      title: metadata.subject.trim().isEmpty
          ? 'كتاب رسمي'
          : metadata.subject.trim(),
      author: metadata.sender.trim().isEmpty
          ? 'أرشيف الكتب'
          : metadata.sender.trim(),
      creator: 'أرشيف الكتب',
      subject: _buildMetadataSubjectLine(metadata),
      keywords: [
        if (metadata.issueNumber.trim().isNotEmpty) metadata.issueNumber.trim(),
        if (metadata.issueDate.trim().isNotEmpty) metadata.issueDate.trim(),
        if (metadata.subject.trim().isNotEmpty) metadata.subject.trim(),
      ].join(', '),
    );

    for (final page in processedPages) {
      final imageProvider = pw.MemoryImage(page.bytes);
      final format =
          page.isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;

      doc.addPage(
        pw.Page(
          pageFormat: format,
          margin: const pw.EdgeInsets.all(10),
          build: (_) => pw.Center(
            child: pw.Image(
              imageProvider,
              fit: pw.BoxFit.contain,
            ),
          ),
        ),
      );
    }

    return doc.save();
  }

  /// Builds and writes the PDF directly to [outputFile].
  Future<File> savePdfToFile({
    required List<String> imagePaths,
    required DocumentMetadata metadata,
    required File outputFile,
    ScanColorMode colorMode = ScanColorMode.enhancedColor,
    List<int>? pageQuarterTurns,
  }) async {
    final bytes = await buildPdfBytes(
      imagePaths: imagePaths,
      metadata: metadata,
      colorMode: colorMode,
      pageQuarterTurns: pageQuarterTurns,
    );
    await outputFile.parent.create(recursive: true);
    await outputFile.writeAsBytes(bytes, flush: true);
    return outputFile;
  }

  static String _buildMetadataSubjectLine(DocumentMetadata metadata) {
    final parts = <String>[
      if (metadata.issueNumber.trim().isNotEmpty)
        'العدد: ${metadata.issueNumber.trim()}',
      if (metadata.issueDate.trim().isNotEmpty)
        'التاريخ: ${metadata.issueDate.trim()}',
      if (metadata.subject.trim().isNotEmpty)
        'الموضوع: ${metadata.subject.trim()}',
    ];
    return parts.join(' | ');
  }
}
