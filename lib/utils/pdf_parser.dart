import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

final RegExp _emailRegex = RegExp(
  r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}',
  caseSensitive: false,
);

List<String> _extractEmailsFromTextSync(String text) {
  return {
    for (final m in _emailRegex.allMatches(text))
      if (m.group(0) != null) m.group(0)!.toLowerCase(),
  }.toList();
}

List<String> _extractPdfSync(Uint8List bytes) {
  final document = PdfDocument(inputBytes: bytes);
  try {
    final text = PdfTextExtractor(document).extractText();
    return _extractEmailsFromTextSync(text);
  } finally {
    document.dispose();
  }
}

List<String> _extractDocxSync(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final buffer = StringBuffer();
  for (final file in archive) {
    if (!file.isFile) continue;
    final lower = file.name.toLowerCase();
    if (lower.startsWith('word/') && lower.endsWith('.xml')) {
      final raw = utf8.decode(file.content as List<int>, allowMalformed: true);
      final plain = raw
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&apos;', "'");
      buffer.writeln(plain);
    }
  }
  return _extractEmailsFromTextSync(buffer.toString());
}

List<String> _extractDocSync(Uint8List bytes) {
  final utf8Text = utf8.decode(bytes, allowMalformed: true);
  // Legacy .doc stores runs in UTF-16LE as well as single-byte; stripping NULs recovers both.
  final noNulls = utf8Text.replaceAll('\u0000', '');
  return _extractEmailsFromTextSync('$utf8Text\n$noNulls');
}

class PdfParser {
  static const List<String> supportedExtensions = [
    'pdf',
    'csv',
    'txt',
    'docx',
    'doc',
    'png',
    'jpg',
    'jpeg',
    'webp',
    'bmp',
  ];

  /// Extracts unique lowercase email addresses from plain text.
  static List<String> extractEmailsFromText(String text) =>
      _extractEmailsFromTextSync(text);

  /// Extracts unique lowercase email addresses from PDF bytes off the UI thread.
  static Future<List<String>> extractEmailsFromPdfBytes(Uint8List bytes) async {
    try {
      return await compute(_extractPdfSync, bytes);
    } catch (_) {
      return [];
    }
  }

  /// Extracts unique lowercase email addresses from `.docx` bytes off the UI thread.
  static Future<List<String>> extractEmailsFromDocxBytes(Uint8List bytes) async {
    try {
      return await compute(_extractDocxSync, bytes);
    } catch (_) {
      return [];
    }
  }

  /// Extracts unique lowercase email addresses from legacy `.doc` bytes off the UI thread.
  static Future<List<String>> extractEmailsFromDocBytes(Uint8List bytes) async {
    try {
      return await compute(_extractDocSync, bytes);
    } catch (_) {
      return [];
    }
  }

  /// Extracts unique lowercase email addresses from an image using on-device OCR.
  static Future<List<String>> extractEmailsFromImage({
    String? path,
    Uint8List? bytes,
    String ext = 'png',
  }) async {
    if (!(Platform.isAndroid || Platform.isIOS)) return [];
    File? tempFile;
    TextRecognizer? recognizer;
    try {
      String? targetPath = path;
      if ((targetPath == null || targetPath.isEmpty) && bytes != null) {
        tempFile = File(
          '${Directory.systemTemp.path}/mailflow_ocr_${DateTime.now().microsecondsSinceEpoch}.$ext',
        );
        await tempFile.writeAsBytes(bytes, flush: true);
        targetPath = tempFile.path;
      }
      if (targetPath == null || targetPath.isEmpty) return [];
      recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      final recognized = await recognizer.processImage(InputImage.fromFilePath(targetPath));
      return _extractEmailsFromTextSync(recognized.text);
    } catch (_) {
      return [];
    } finally {
      await recognizer?.close();
      if (tempFile != null && await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
    }
  }

  /// Dispatches extraction for PDF, Word (`.docx`/`.doc`), and image files.
  static Future<List<String>> extractEmailsFromFile({
    required String name,
    Uint8List? bytes,
    String? path,
  }) async {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    Future<Uint8List?> loadBytes() async {
      if (bytes != null) return bytes;
      if (path != null && path.isNotEmpty) return File(path).readAsBytes();
      return null;
    }

    switch (ext) {
      case 'pdf':
        final data = await loadBytes();
        return data == null ? [] : extractEmailsFromPdfBytes(data);
      case 'docx':
        final data = await loadBytes();
        return data == null ? [] : extractEmailsFromDocxBytes(data);
      case 'doc':
        final data = await loadBytes();
        return data == null ? [] : extractEmailsFromDocBytes(data);
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'webp':
      case 'bmp':
      case 'heic':
      case 'gif':
        return extractEmailsFromImage(path: path, bytes: bytes, ext: ext);
      default:
        final data = await loadBytes();
        if (data == null) return [];
        return _extractEmailsFromTextSync(utf8.decode(data, allowMalformed: true));
    }
  }
}
