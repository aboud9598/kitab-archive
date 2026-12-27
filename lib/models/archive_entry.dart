import 'dart:io';

/// Represents a folder inside the local PDF archive.
class ArchiveFolder {
  const ArchiveFolder({
    required this.name,
    required this.relativePath,
    required this.directory,
    required this.pdfCount,
    required this.subfolderCount,
  });

  final String name;
  final String relativePath;
  final Directory directory;
  final int pdfCount;
  final int subfolderCount;
}

/// Represents a saved PDF document inside the local archive.
class ArchivedPdf {
  const ArchivedPdf({
    required this.fileName,
    required this.relativePath,
    required this.folderRelativePath,
    required this.file,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final String fileName;
  final String relativePath;
  final String folderRelativePath;
  final File file;
  final int sizeBytes;
  final DateTime modifiedAt;

  String get displayName => fileName.toLowerCase().endsWith('.pdf')
      ? fileName.substring(0, fileName.length - 4)
      : fileName;

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}
