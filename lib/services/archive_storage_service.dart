import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/archive_entry.dart';
import 'filename_formatter.dart';

/// Pure filesystem-based PDF archive organized inside folders (no database required).
class ArchiveStorageService {
  ArchiveStorageService({this.rootDirOverride});

  static const String _archiveFolderName = 'KitabArchive';
  static const List<String> defaultTopFolders = [
    'كتب واردة',
    'كتب صادرة',
    'عام',
  ];

  final Directory? rootDirOverride;
  Directory? _cachedRoot;

  /// Returns (and initializes) the archive root directory.
  Future<Directory> getRootDirectory() async {
    if (_cachedRoot != null) return _cachedRoot!;

    final Directory root;
    if (rootDirOverride != null) {
      root = rootDirOverride!;
    } else {
      final docs = await getApplicationDocumentsDirectory();
      root = Directory(p.join(docs.path, _archiveFolderName));
    }

    final existed = await root.exists();
    if (!existed) {
      await root.create(recursive: true);
    }

    // Create default folders on a brand-new archive directory.
    if (!existed || await _isDirectoryEmpty(root)) {
      for (final folderName in defaultTopFolders) {
        await Directory(p.join(root.path, folderName)).create(recursive: true);
      }
    }

    _cachedRoot = root;
    return root;
  }

  /// Resolves a relative folder path (empty string for archive root).
  Future<Directory> resolveFolder(String relativePath) async {
    final root = await getRootDirectory();
    final trimmed = _normalizeRelative(relativePath);
    if (trimmed.isEmpty) return root;
    return Directory(p.joinAll([root.path, ...trimmed.split('/')]));
  }

  /// Returns immediate subfolders inside [relativePath] with recursive PDF counts.
  Future<List<ArchiveFolder>> listFolders({String relativePath = ''}) async {
    final dir = await resolveFolder(relativePath);
    if (!await dir.exists()) return [];

    final root = await getRootDirectory();
    final entries = await dir.list(followLinks: false).toList();
    final folders = <ArchiveFolder>[];

    for (final entity in entries) {
      if (entity is! Directory) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;

      final rel = _normalizeRelative(p.relative(entity.path, from: root.path));
      final stats = await _countFolderContents(entity);
      folders.add(
        ArchiveFolder(
          name: name,
          relativePath: rel,
          directory: entity,
          pdfCount: stats.pdfCount,
          subfolderCount: stats.subfolderCount,
        ),
      );
    }

    folders.sort((a, b) => a.name.compareTo(b.name));
    return folders;
  }

  /// Returns PDF files directly inside [relativePath], sorted newest first.
  Future<List<ArchivedPdf>> listPdfs({String relativePath = ''}) async {
    final dir = await resolveFolder(relativePath);
    if (!await dir.exists()) return [];

    final root = await getRootDirectory();
    final entries = await dir.list(followLinks: false).toList();
    final pdfs = <ArchivedPdf>[];

    for (final entity in entries) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.toLowerCase().endsWith('.pdf')) continue;

      final stat = await entity.stat();
      final rel = _normalizeRelative(p.relative(entity.path, from: root.path));
      final folderRel = _normalizeRelative(
        p.relative(entity.parent.path, from: root.path),
      );
      pdfs.add(
        ArchivedPdf(
          fileName: name,
          relativePath: rel,
          folderRelativePath: folderRel == '.' ? '' : folderRel,
          file: entity,
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
        ),
      );
    }

    pdfs.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return pdfs;
  }

  /// Returns every top-level folder path plus nested non-empty subfolders for pickers.
  Future<List<String>> listAllFolderPaths() async {
    final root = await getRootDirectory();
    final paths = <String>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! Directory) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      final rel = _normalizeRelative(p.relative(entity.path, from: root.path));
      if (rel.isNotEmpty) {
        paths.add(rel);
      }
    }
    paths.sort();
    return paths;
  }

  /// Searches PDF filenames recursively across the whole archive.
  Future<List<ArchivedPdf>> searchPdfs(String query) async {
    final cleanQuery = FilenameFormatter.normalizeDigits(query.trim())
        .toLowerCase();
    final root = await getRootDirectory();
    final results = <ArchivedPdf>[];

    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.toLowerCase().endsWith('.pdf')) continue;

      final normalizedName = FilenameFormatter.normalizeDigits(name)
          .toLowerCase();
      final rel = _normalizeRelative(p.relative(entity.path, from: root.path));
      final folderRel = _normalizeRelative(
        p.relative(entity.parent.path, from: root.path),
      );
      final normalizedRel = FilenameFormatter.normalizeDigits(rel)
          .toLowerCase();

      if (cleanQuery.isEmpty ||
          normalizedName.contains(cleanQuery) ||
          normalizedRel.contains(cleanQuery)) {
        final stat = await entity.stat();
        results.add(
          ArchivedPdf(
            fileName: name,
            relativePath: rel,
            folderRelativePath: folderRel == '.' ? '' : folderRel,
            file: entity,
            sizeBytes: stat.size,
            modifiedAt: stat.modified,
          ),
        );
      }
    }

    results.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return results;
  }

  /// Total count of PDFs in the entire archive.
  Future<int> totalPdfCount() async {
    final root = await getRootDirectory();
    var count = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File && entity.path.toLowerCase().endsWith('.pdf')) {
        count++;
      }
    }
    return count;
  }

  /// Creates a subfolder inside [parentRelativePath] and returns its relative path.
  Future<String> createFolder({
    required String name,
    String parentRelativePath = '',
  }) async {
    final cleanName = FilenameFormatter.sanitizeFolderName(name);
    if (cleanName.isEmpty) {
      throw ArgumentError('اسم المجلد غير صالح.');
    }

    final parentDir = await resolveFolder(parentRelativePath);
    final newDir = Directory(p.join(parentDir.path, cleanName));
    if (!await newDir.exists()) {
      await newDir.create(recursive: true);
    }

    final root = await getRootDirectory();
    return _normalizeRelative(p.relative(newDir.path, from: root.path));
  }

  /// Computes a destination folder path (optionally appending `YYYY/MM`).
  Future<Directory> prepareDestinationDirectory({
    required String baseFolderRelativePath,
    required bool useYearMonthSubfolders,
    required String issueDate,
  }) async {
    final cleanBase = _normalizeRelative(baseFolderRelativePath);
    String targetRel = cleanBase;

    if (useYearMonthSubfolders) {
      final (year, month) = FilenameFormatter.extractYearMonth(issueDate);
      targetRel = cleanBase.isEmpty ? '$year/$month' : '$cleanBase/$year/$month';
    }

    final dir = await resolveFolder(targetRel);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Renames an archived PDF while preserving uniqueness and `.pdf` extension.
  Future<File> renamePdf(ArchivedPdf pdf, String newName) async {
    final baseName = newName.toLowerCase().endsWith('.pdf')
        ? newName.substring(0, newName.length - 4)
        : newName;
    final cleanBase = FilenameFormatter.sanitizeSegment(
      baseName,
      convertDigits: false,
      maxLength: 140,
      replaceSlashesWithDash: true,
    );
    if (cleanBase.isEmpty) {
      throw ArgumentError('اسم الملف غير صالح.');
    }

    final desired = '$cleanBase.pdf';
    if (desired == pdf.fileName) return pdf.file;

    final targetFile = await FilenameFormatter.ensureUniqueFile(
      pdf.file.parent,
      desired,
    );
    return pdf.file.rename(targetFile.path);
  }

  /// Moves a PDF into [targetFolderRelativePath].
  Future<File> movePdf(ArchivedPdf pdf, String targetFolderRelativePath) async {
    final targetDir = await resolveFolder(targetFolderRelativePath);
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final targetFile = await FilenameFormatter.ensureUniqueFile(
      targetDir,
      pdf.fileName,
    );
    return pdf.file.rename(targetFile.path);
  }

  Future<void> deletePdf(ArchivedPdf pdf) async {
    if (await pdf.file.exists()) {
      await pdf.file.delete();
    }
  }

  Future<void> deleteFolder(ArchiveFolder folder, {bool recursive = false}) async {
    if (await folder.directory.exists()) {
      await folder.directory.delete(recursive: recursive);
    }
  }

  /// Deletes a folder only if it is empty; returns true if deleted.
  Future<bool> deleteFolderIfEmpty(ArchiveFolder folder) async {
    if (!await folder.directory.exists()) return false;
    if (await _isDirectoryEmpty(folder.directory)) {
      await folder.directory.delete();
      return true;
    }
    return false;
  }

  Future<bool> _isDirectoryEmpty(Directory dir) async {
    return (await dir.list(followLinks: false).isEmpty);
  }

  Future<({int pdfCount, int subfolderCount})> _countFolderContents(
    Directory dir,
  ) async {
    var pdfCount = 0;
    var subfolderCount = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is Directory && !p.basename(entity.path).startsWith('.')) {
        subfolderCount++;
      } else if (entity is File && entity.path.toLowerCase().endsWith('.pdf')) {
        pdfCount++;
      }
    }

    // Count nested PDFs recursively so top-level cards show total books inside.
    if (subfolderCount > 0) {
      pdfCount = 0;
      await for (final entity
          in dir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.toLowerCase().endsWith('.pdf')) {
          pdfCount++;
        }
      }
    }

    return (pdfCount: pdfCount, subfolderCount: subfolderCount);
  }

  String _normalizeRelative(String input) {
    final normalized = input
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+|/+$'), '');
    if (normalized == '.' || normalized.isEmpty) return '';
    return normalized;
  }
}
