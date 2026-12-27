import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../models/app_settings.dart';
import '../models/document_metadata.dart';
import 'filename_formatter.dart';

/// Error thrown when Gemini metadata extraction fails with an Arabic user message.
class GeminiOcrException implements Exception {
  const GeminiOcrException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Uses the Gemini REST API to extract `issue_number`, `issue_date`, and `subject`
/// from scanned Arabic official letters (الكتب الرسمية).
class GeminiOcrService {
  GeminiOcrService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String _extractionPrompt = '''
أنت خبير في قراءة وأرشفة الكتب الرسمية العربية والعراقية (مراسلات الدوائر والمؤسسات والشركات).
اقرأ صورة الكتاب الرسمي المرفقة واستخرج البيانات التالية بدقة عالية حتى لو كانت مكتوبة بخط اليد أو داخل ختم الصادر/الوارد:

1. issue_number (رقم العدد): رقم الكتاب أو العدد المكتوب بجانب كلمة "العدد:" أو "رقم الكتاب:" أو في ختم الصادر. اكتب الرقم/الرموز كما هي بدون كلمة "العدد". إذا لم يوجد اتركه فارغاً "".
2. issue_date (تاريخ الإصدار): تاريخ إصدار الكتاب المكتوب بجانب كلمة "التاريخ:" أو داخل ختم الصادر. فضّل التاريخ الميلادي وحوّله إلى الصيغة YYYY-MM-DD (مثال: 2026-12-26). استخدم الأرقام الإنجليزية 0-9. إذا لم يوجد اتركه فارغاً "".
3. subject (موضوع الكتاب): عنوان/موضوع الكتاب الرسمي الموجود عادة بعد "م/" أو "الموضوع:". اجعله مختصراً وواضحاً بدون الرمز "م/" وبدون علامات تنصيص أو نقاط في النهاية، وبطول مناسب ليكون اسم ملف PDF.
4. sender (الجهة المرسلة): اسم الوزارة أو الدائرة أو الشركة المرسلة في ترويسة الكتاب إن وُجد، وإلا "".

مهم جداً: لا تخمّن بيانات غير موجودة في الصورة. أرجع النتيجة بصيغة JSON فقط.
''';

  /// Extracts metadata from the given scanned image file paths (uses up to first 2 pages).
  Future<DocumentMetadata> extractMetadata({
    required List<String> imagePaths,
    required String apiKey,
    String model = AppSettings.defaultModel,
    bool normalizeArabicDigits = true,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const GeminiOcrException(
        'لم يتم إدخال مفتاح Gemini API. افتح الإعدادات وأضف المفتاح أولاً.',
      );
    }
    if (imagePaths.isEmpty) {
      throw const GeminiOcrException('لا توجد صور لاستخراج البيانات منها.');
    }

    final cleanModel =
        model.trim().isEmpty ? AppSettings.defaultModel : model.trim();
    final pagesToSend = imagePaths.take(2).toList();
    final parts = <Map<String, dynamic>>[
      {'text': _extractionPrompt},
    ];

    for (final path in pagesToSend) {
      final jpegBytes = await _prepareImageForOcr(path);
      parts.add({
        'inline_data': {
          'mime_type': 'image/jpeg',
          'data': base64Encode(jpegBytes),
        },
      });
    }

    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$cleanModel:generateContent',
    );

    final body = jsonEncode({
      'contents': [
        {
          'role': 'user',
          'parts': parts,
        },
      ],
      'generationConfig': {
        'temperature': 0.1,
        'responseMimeType': 'application/json',
        'responseSchema': {
          'type': 'OBJECT',
          'properties': {
            'issue_number': {'type': 'STRING'},
            'issue_date': {'type': 'STRING'},
            'subject': {'type': 'STRING'},
            'sender': {'type': 'STRING'},
          },
          'required': ['issue_number', 'issue_date', 'subject'],
        },
      },
    });

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': trimmedKey,
            },
            body: body,
          )
          .timeout(const Duration(seconds: 45));
    } on TimeoutException {
      throw const GeminiOcrException(
        'انتهت مهلة الاتصال بخدمة الذكاء الاصطناعي. تأكد من الإنترنت وحاول مجدداً.',
      );
    } on SocketException {
      throw const GeminiOcrException(
        'تعذر الاتصال بالإنترنت. تحقق من الشبكة وحاول مجدداً.',
      );
    }

    if (response.statusCode != 200) {
      throw GeminiOcrException(
        _friendlyHttpError(response.statusCode, response.body),
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw const GeminiOcrException(
        'لم يرجع الذكاء الاصطناعي أي نتيجة لهذه الصورة. يمكنك إدخال البيانات يدوياً.',
      );
    }

    final content =
        (candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>?;
    final responseParts = content?['parts'] as List<dynamic>?;
    final rawText = responseParts
            ?.whereType<Map<String, dynamic>>()
            .map((part) => (part['text'] ?? '').toString())
            .join('\n')
            .trim() ??
        '';

    if (rawText.isEmpty) {
      throw const GeminiOcrException(
        'الاستجابة المستلمة فارغة. يمكنك إعادة المحاولة أو إدخال البيانات يدوياً.',
      );
    }

    final parsed = parseExtractionJson(rawText);
    return DocumentMetadata(
      issueNumber: normalizeArabicDigits
          ? FilenameFormatter.normalizeDigits(parsed.issueNumber)
          : parsed.issueNumber,
      issueDate: parsed.issueDate.isEmpty
          ? ''
          : FilenameFormatter.normalizeDate(
              parsed.issueDate,
              convertDigits: normalizeArabicDigits,
            ),
      subject: parsed.subject
          .replaceFirst(RegExp(r'^(م\s*/\s*|الموضوع\s*:\s*)'), '')
          .trim(),
      sender: parsed.sender,
    );
  }

  /// Sends a lightweight text prompt to confirm the API key and model work.
  Future<void> testApiKey({
    required String apiKey,
    String model = AppSettings.defaultModel,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const GeminiOcrException('أدخل مفتاح Gemini API أولاً.');
    }
    final cleanModel =
        model.trim().isEmpty ? AppSettings.defaultModel : model.trim();
    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$cleanModel:generateContent',
    );

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': trimmedKey,
            },
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': 'أجب بكلمة واحدة: جاهز'},
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const GeminiOcrException('انتهت مهلة اختبار الاتصال.');
    } on SocketException {
      throw const GeminiOcrException('لا يوجد اتصال بالإنترنت.');
    }

    if (response.statusCode != 200) {
      throw GeminiOcrException(
        _friendlyHttpError(response.statusCode, response.body),
        statusCode: response.statusCode,
      );
    }
  }

  /// Parses JSON text even if wrapped in markdown fences or extra prose.
  static DocumentMetadata parseExtractionJson(String rawText) {
    var cleaned = rawText.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }

    Map<String, dynamic>? jsonMap;
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) {
        jsonMap = decoded;
      }
    } catch (_) {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start != -1 && end > start) {
        final slice = cleaned.substring(start, end + 1);
        final decoded = jsonDecode(slice);
        if (decoded is Map<String, dynamic>) {
          jsonMap = decoded;
        }
      }
    }

    if (jsonMap == null) {
      throw const GeminiOcrException(
        'تعذر تفسير البيانات المستخرجة من الذكاء الاصطناعي.',
      );
    }

    return DocumentMetadata.fromJson(jsonMap);
  }

  /// Downscales and re-encodes a scanned image in a background isolate for fast OCR uploads.
  static Future<Uint8List> _prepareImageForOcr(String filePath) async {
    final rawBytes = await File(filePath).readAsBytes();
    return Isolate.run(() {
      final decoded = img.decodeImage(rawBytes);
      if (decoded == null) {
        return rawBytes;
      }
      var processed = img.bakeOrientation(decoded);
      const maxDimension = 1600;
      if (processed.width > maxDimension || processed.height > maxDimension) {
        if (processed.width >= processed.height) {
          processed = img.copyResize(processed, width: maxDimension);
        } else {
          processed = img.copyResize(processed, height: maxDimension);
        }
      }
      return Uint8List.fromList(img.encodeJpg(processed, quality: 82));
    });
  }

  String _friendlyHttpError(int statusCode, String body) {
    String? apiMessage;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic>) {
          apiMessage = err['message']?.toString();
        }
      }
    } catch (_) {}

    if (statusCode == 400 &&
        (apiMessage?.toLowerCase().contains('api key') ?? false)) {
      return 'مفتاح Gemini API غير صالح. تأكد من نسخه بشكل صحيح من Google AI Studio.';
    }
    if (statusCode == 401 || statusCode == 403) {
      return 'مفتاح Gemini API غير مصرح له أو منتهي الصلاحية.';
    }
    if (statusCode == 404) {
      return 'اسم الموديل غير موجود. جرّب استخدام gemini-2.5-flash في الإعدادات.';
    }
    if (statusCode == 429) {
      return 'تم تجاوز الحد المسموح مؤقتاً لطلبات Gemini API. انتظر قليلاً ثم أعد المحاولة.';
    }
    return 'فشل الاتصال بـ Gemini (خطأ $statusCode)${apiMessage != null ? ': $apiMessage' : ''}';
  }
}
