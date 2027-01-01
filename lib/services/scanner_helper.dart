import 'package:cunning_document_scanner/cunning_document_scanner.dart';

/// Shared helper that launches the document scanner with auto-capture, edge detection,
/// perspective crop, and maximum image quality on both Android and iOS.
class ScannerHelper {
  ScannerHelper._();

  static Future<List<String>> scanPages({
    required int maxPages,
    ScannerSource source = ScannerSource.cameraAndGallery,
  }) async {
    final result = await CunningDocumentScanner.scanDocuments(
      noOfPages: maxPages.clamp(1, 100),
      scannerSource: source,
      output: ScanOutput.images,
      androidScannerMode: AndroidScannerMode.full,
      iosScannerOptions: IosScannerOptions(
        imageFormat: IosImageFormat.jpg,
        jpgCompressionQuality: 0.95,
        defaultFilter: IosDocumentFilter.color,
        showFilterBar: true,
      ),
    );
    if (result == null) return [];
    return result.images;
  }
}
