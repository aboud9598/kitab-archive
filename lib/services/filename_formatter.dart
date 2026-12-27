import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/app_settings.dart';
import '../models/document_metadata.dart';

/// Utilities for normalizing Arabic official-letter metadata into safe PDF filenames.
class FilenameFormatter {
  FilenameFormatter._();

  static const Map<String, String> _arabicDigitMap = {
    '٠': '0',
    '١': '1',
    '٢': '2',
    '٣': '3',
    '٤': '4',
    '٥': '5',
    '٦': '6',
    '٧': '7',
    '٨': '8',
    '٩': '9',
    '۰': '0',
    '۱': '1',
    '۲': '2',
    '۳': '3',
    '۴': '4',
    '۵': '5',
    '۶': '6',
    '۷': '7',
    '۸': '8',
    '۹': '9',
  };

  /// Converts Eastern Arabic-Indic and Persian digits to Western ASCII digits.
  static String normalizeDigits(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_arabicDigitMap[char] ?? char);
    }
    return buffer.toString();
  }

  /// Cleans an individual segment so it is safe on Android, iOS, Windows, and macOS.
  static String sanitizeSegment(
    String input, {
    bool convertDigits = true,
    int maxLength = 80,
    bool replaceSlashesWithDash = true,
  }) {
    var value = input.trim();
    if (convertDigits) {
      value = normalizeDigits(value);
    }

    // Replace newlines, tabs, and non-breaking spaces with regular spaces.
    value = value.replaceAll(RegExp(r'[\r\n\t\u00A0]+'), ' ');

    if (replaceSlashesWithDash) {
      value = value.replaceAll(RegExp(r'[/\\]+'), '-');
    } else {
      value = value.replaceAll(RegExp(r'[/\\]+'), ' ');
    }

    // Remove filesystem-reserved, control characters, and Arabic question mark.
    value = value.replaceAll(RegExp(r'[:*?"<>|؟\x00-\x1F\x7F]'), '');

    // Collapse repeated spaces and dashes.
    value = value.replaceAll(RegExp(r'\s+'), ' ');
    value = value.replaceAll(RegExp(r'\s*-\s*-+\s*'), '-');

    // Trim trailing/leading punctuation that breaks filenames on Windows/mobile.
    value = value.replaceAll(RegExp(r'^[\s.\-_]+|[\s.\-_]+$'), '');

    if (value.length > maxLength) {
      value = value.substring(0, maxLength).trim();
      value = value.replaceAll(RegExp(r'[\s.\-_]+$'), '');
    }

    return value;
  }

  /// Normalizes common date strings like `26/12/2026`, `٢٠٢٦/١٢/٢٦`, or `2026-1-5`
  /// into `YYYY-MM-DD`. Returns sanitized text if it doesn't match a known date.
  static String normalizeDate(String input, {bool convertDigits = true}) {
    var value = convertDigits ? normalizeDigits(input.trim()) : input.trim();
    value = value.replaceAll(RegExp(r'[\s]+'), '');

    final ymdMatch = RegExp(r'^(\d{4})[/\-.](\d{1,2})[/\-.](\d{1,2})$')
        .firstMatch(value);
    if (ymdMatch != null) {
      final y = ymdMatch.group(1)!;
      final m = int.tryParse(ymdMatch.group(2)!);
      final d = int.tryParse(ymdMatch.group(3)!);
      if (m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
      }
    }

    final dmyMatch = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4})$')
        .firstMatch(value);
    if (dmyMatch != null) {
      final d = int.tryParse(dmyMatch.group(1)!);
      final m = int.tryParse(dmyMatch.group(2)!);
      final y = dmyMatch.group(3)!;
      if (m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
      }
    }

    return sanitizeSegment(value, convertDigits: convertDigits, maxLength: 32);
  }

  /// Extracts `(year, month)` for automatic `YYYY/MM` folder organization.
  static (String year, String month) extractYearMonth(
    String rawDate, {
    DateTime? fallback,
  }) {
    final normalized = normalizeDate(rawDate, convertDigits: true);
    final match = RegExp(r'^(\d{4})-(\d{2})-\d{2}$').firstMatch(normalized);
    if (match != null) {
      return (match.group(1)!, match.group(2)!);
    }
    final now = fallback ?? DateTime.now();
    return (
      now.year.toString(),
      now.month.toString().padLeft(2, '0'),
    );
  }

  /// Formats the final `.pdf` filename from [metadata].
  static String buildPdfFileName(
    DocumentMetadata metadata, {
    FilenameTemplate template = FilenameTemplate.numberDateSubject,
    bool normalizeArabicDigits = true,
    DateTime? fallbackTimestamp,
  }) {
    final numPart = sanitizeSegment(
      metadata.issueNumber,
      convertDigits: normalizeArabicDigits,
      maxLength: 40,
      replaceSlashesWithDash: true,
    );
    final datePart = normalizeDate(
      metadata.issueDate,
      convertDigits: normalizeArabicDigits,
    );
    final subjectPart = sanitizeSegment(
      metadata.subject,
      convertDigits: normalizeArabicDigits,
      maxLength: 90,
      replaceSlashesWithDash: false,
    );

    final ordered = switch (template) {
      FilenameTemplate.numberDateSubject => [numPart, datePart, subjectPart],
      FilenameTemplate.dateNumberSubject => [datePart, numPart, subjectPart],
      FilenameTemplate.subjectNumberDate => [subjectPart, numPart, datePart],
    };

    final nonEmpty = ordered.where((part) => part.isNotEmpty).toList();
    if (nonEmpty.isEmpty) {
      final ts = fallbackTimestamp ?? DateTime.now();
      final fallback =
          'كتاب_${ts.year}-${ts.month.toString().padLeft(2, '0')}-${ts.day.toString().padLeft(2, '0')}_${ts.hour.toString().padLeft(2, '0')}${ts.minute.toString().padLeft(2, '0')}';
      return '$fallback.pdf';
    }

    var baseName = nonEmpty.join(' - ');
    if (baseName.length > 140) {
      baseName = baseName.substring(0, 140).trim();
      baseName = baseName.replaceAll(RegExp(r'[\s.\-_]+$'), '');
    }
    return '$baseName.pdf';
  }

  /// Ensures a filename does not overwrite an existing file in [directory].
  static Future<File> ensureUniqueFile(
    Directory directory,
    String desiredFileName,
  ) async {
    var cleanName = desiredFileName.trim();
    if (!cleanName.toLowerCase().endsWith('.pdf')) {
      cleanName = '$cleanName.pdf';
    }

    final base = p.basenameWithoutExtension(cleanName);
    var candidate = File(p.join(directory.path, cleanName));
    var counter = 2;
    while (await candidate.exists()) {
      candidate = File(p.join(directory.path, '$base ($counter).pdf'));
      counter++;
    }
    return candidate;
  }

  /// Sanitizes a user-entered folder name.
  static String sanitizeFolderName(String input) {
    return sanitizeSegment(
      input,
      convertDigits: false,
      maxLength: 50,
      replaceSlashesWithDash: false,
    );
  }
}
