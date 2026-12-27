import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/app_settings.dart';
import '../models/document_metadata.dart';

/// Builds compact, high-clarity multi-page PDFs from scanned images with embedded metadata.
class PdfService {
  const PdfService();

  /// Encodes [imagePaths] into a PDF document with A4 sizing and optional scan filters.
  Future<Uint8List> buildPdfBytes({
    required List<String> imagePaths,
    required DocumentMetadata metadata,
    ScanColorMode colorMode = ScanColorMode.original,
  }) async {
    if (imagePaths.isEmpty) {
      throw ArgumentError('At least one page image is required to build a PDF.');
    }

    final processedPages = <({Uint8List bytes, bool isLandscape})>[];
    for (final path in imagePaths) {
      final rawBytes = await File(path).readAsBytes();
      final page = await Isolate.run(
        () => _processPageImage(rawBytes, colorMode),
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
          margin: const pw.EdgeInsets.all(12),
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
    ScanColorMode colorMode = ScanColorMode.original,
  }) async {
    final bytes = await buildPdfBytes(
      imagePaths: imagePaths,
      metadata: metadata,
      colorMode: colorMode,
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

  static ({Uint8List bytes, bool isLandscape}) _processPageImage(
    Uint8List rawBytes,
    ScanColorMode colorMode,
  ) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      return (bytes: rawBytes, isLandscape: false);
    }

    var working = img.bakeOrientation(decoded);

    const maxDim = 2000;
    if (working.width > maxDim || working.height > maxDim) {
      if (working.width >= working.height) {
        working = img.copyResize(working, width: maxDim);
      } else {
        working = img.copyResize(working, height: maxDim);
      }
    }

    switch (colorMode) {
      case ScanColorMode.original:
        break;
      case ScanColorMode.grayscale:
        working = img.grayscale(working);
        working = img.adjustColor(working, contrast: 1.18, brightness: 1.04);
      case ScanColorMode.blackAndWhite:
        working = img.grayscale(working);
        working = img.adjustColor(working, contrast: 1.55, brightness: 1.12);
        // Push very bright paper tones cleanly to pure white.
        for (final pixel in working) {
          final luma = pixel.r;
          final output = luma > 185 ? 255 : (luma < 90 ? 0 : luma.toInt());
          pixel
            ..r = output
            ..g = output
            ..b = output;
        }
    }

    final encoded = Uint8List.fromList(
      img.encodeJpg(
        working,
        quality: colorMode == ScanColorMode.original ? 84 : 78,
      ),
    );
    return (
      bytes: encoded,
      isLandscape: working.width > working.height,
    );
  }
}
