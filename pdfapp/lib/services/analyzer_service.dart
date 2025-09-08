import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:pdf_render/pdf_render.dart';

class AnalyzerService {
  static final TextRecognizer _textRecognizer = TextRecognizer();

  // Source detection from file path
  static String detectSourceFromPath(String filePath) {
    final path = filePath.toLowerCase();
    
    if (path.contains('whatsapp')) return 'WhatsApp';
    if (path.contains('telegram')) return 'Telegram';
    if (path.contains('drive') || path.contains('google')) return 'Drive';
    if (path.contains('download')) return 'Downloads';
    if (path.contains('email') || path.contains('gmail')) return 'Email';
    
    return 'Unknown';
  }

  // Extract WhatsApp chat info from path
  static (String chatType, String? chatName) extractWhatsappChatInfo(String filePath) {
    final segments = filePath.split('/');
    final whatsappIndex = segments.indexWhere((s) => s.toLowerCase().contains('whatsapp'));
    
    if (whatsappIndex == -1) return ('Unknown', null);
    
    // Look for chat indicators in subsequent segments
    for (int i = whatsappIndex + 1; i < segments.length; i++) {
      final segment = segments[i].toLowerCase();
      
      if (segment.contains('group')) {
        return ('Group', _cleanChatName(segments[i]));
      }
      if (segment.contains('private') || segment.contains('personal')) {
        return ('Personal', _cleanChatName(segments[i]));
      }
    }
    
    // Fallback: use parent directory name
    if (segments.length > 1) {
      final parentDir = segments[segments.length - 2];
      return ('Unknown', _cleanChatName(parentDir));
    }
    
    return ('Unknown', null);
  }

  static String _cleanChatName(String name) {
    return name
        .replaceAll(RegExp(r'[_\-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  // Extract text from PDF
  static Future<(String text, int pages)> extractTextFromPdf(String filePath) async {
    try {
      final doc = await PdfDocument.openFile(filePath);
      final pageCount = doc.pageCount;
      final maxPages = pageCount > 5 ? 5 : pageCount;
      
      StringBuffer textBuffer = StringBuffer();
      
      for (int i = 1; i <= maxPages; i++) {
        try {
          final page = await doc.getPage(i);
          final text = await page.render(
            width: 300,
            height: 400,
            format: PdfPageFormat.jpeg,
          );
          // Note: pdf_render doesn't directly extract text
          // This is a placeholder - you'd need platform channel for text extraction
          page.close();
        } catch (e) {
          print('Error rendering page $i: $e');
        }
      }
      
      doc.dispose();
      
      // If no text extracted, return empty string to trigger OCR
      return (textBuffer.toString(), pageCount);
    } catch (e) {
      print('Error extracting text from PDF: $e');
      return ('', 0);
    }
  }

  // OCR PDF pages using ML Kit
  static Future<String> ocrPdfPages(String filePath, {int maxPages = 3}) async {
    try {
      final doc = await PdfDocument.openFile(filePath);
      final pageCount = doc.pageCount;
      final pagesToProcess = pageCount > maxPages ? maxPages : pageCount;
      
      StringBuffer ocrText = StringBuffer();
      
      for (int i = 1; i <= pagesToProcess; i++) {
        try {
          final page = await doc.getPage(i);
          final image = await page.render(
            width: 1200,
            height: 1600,
            format: PdfPageFormat.jpeg,
          );
          
          final inputImage = InputImage.fromBytes(
            bytes: image.bytes,
            metadata: InputImageMetadata(
              size: Size(image.width.toDouble(), image.height.toDouble()),
              rotation: InputImageRotation.rotation0deg,
              format: InputImageFormat.jpeg,
              bytesPerRow: image.width * 3,
            ),
          );
          
          final RecognizedText recognizedText = await _textRecognizer.processImage(inputImage);
          ocrText.writeln(recognizedText.text);
          
          page.close();
        } catch (e) {
          print('Error OCR processing page $i: $e');
        }
      }
      
      doc.dispose();
      return ocrText.toString();
    } catch (e) {
      print('Error during OCR: $e');
      return '';
    }
  }

  // Categorize content based on keywords
  static (String category, int confidence) categorizeContent(String text, String filename) {
    final content = '${filename.toLowerCase()} ${text.toLowerCase()}';
    
    final categories = {
      'Exams': ['exam', 'test', 'quiz', 'midterm', 'final', 'assessment'],
      'Lecture': ['lecture', 'slides', 'presentation', 'class', 'lesson'],
      'Assignment': ['assignment', 'homework', 'project', 'report', 'essay'],
      'Notes': ['notes', 'summary', 'review', 'study'],
      'Reference': ['reference', 'manual', 'guide', 'handbook', 'documentation'],
      'Bills': ['bill', 'invoice', 'receipt', 'payment', 'statement'],
      'Forms': ['form', 'application', 'request', 'declaration'],
    };
    
    String bestCategory = 'Uncategorized';
    int maxScore = 0;
    
    categories.forEach((category, keywords) {
      int score = 0;
      for (String keyword in keywords) {
        if (filename.toLowerCase().contains(keyword)) score += 3;
        if (text.toLowerCase().contains(keyword)) score += 1;
      }
      
      if (score > maxScore) {
        maxScore = score;
        bestCategory = category;
      }
    });
    
    int confidence = maxScore > 0 ? (maxScore * 15).clamp(0, 100) : 0;
    return (bestCategory, confidence);
  }

  // Suggest filename based on content
  static String suggestFilename(String originalName, String text, String category) {
    // Extract course codes (e.g., CS101, MATH203)
    final courseCodeRegex = RegExp(r'\b[A-Z]{2,5}\d{3,4}\b');
    final courseMatch = courseCodeRegex.firstMatch('$originalName $text');
    
    // Extract dates
    final dateRegex = RegExp(r'\b\d{4}[-/]\d{1,2}[-/]\d{1,2}\b');
    final dateMatch = dateRegex.firstMatch('$originalName $text');
    
    // Extract potential title from first line of text
    final lines = text.split('\n').where((line) => line.trim().isNotEmpty).toList();
    String? potentialTitle;
    
    for (String line in lines.take(5)) {
      final cleaned = line.trim();
      if (cleaned.length > 10 && cleaned.length < 100 && 
          !cleaned.contains('Page') && !cleaned.contains('©')) {
        potentialTitle = cleaned;
        break;
      }
    }
    
    // Build suggested name
    List<String> parts = [];
    
    if (courseMatch != null) parts.add(courseMatch.group(0)!);
    if (category != 'Uncategorized') parts.add(category);
    if (potentialTitle != null) {
      parts.add(_sanitizeForFilename(potentialTitle));
    } else {
      parts.add(_sanitizeForFilename(originalName.replaceAll('.pdf', '')));
    }
    if (dateMatch != null) parts.add(dateMatch.group(0)!);
    
    String suggested = parts.join('_');
    return _sanitizeForFilename(suggested).substring(0, 
        suggested.length > 100 ? 100 : suggested.length) + '.pdf';
  }

  static String _sanitizeForFilename(String input) {
    return input
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .toLowerCase();
  }

  // Generate partial hash for duplicate detection
  static Future<String> generatePartialHash(String filePath) async {
    try {
      final file = File(filePath);
      final size = await file.length();
      
      // For small files, hash entire file
      if (size < 1024 * 1024) {
        final bytes = await file.readAsBytes();
        return md5.convert(bytes).toString();
      }
      
      // For larger files, hash first 512KB + last 512KB + size
      final firstChunk = await _readChunk(file, 0, 512 * 1024);
      final lastChunk = await _readChunk(file, size - 512 * 1024, 512 * 1024);
      
      final combined = [...firstChunk, ...lastChunk, ...size.toString().codeUnits];
      return md5.convert(combined).toString();
    } catch (e) {
      print('Error generating hash: $e');
      return '';
    }
  }

  static Future<Uint8List> _readChunk(File file, int offset, int length) async {
    final randomAccessFile = await file.open(mode: FileMode.read);
    await randomAccessFile.setPosition(offset);
    final chunk = await randomAccessFile.read(length);
    await randomAccessFile.close();
    return chunk;
  }

  // Generate full hash for confirmed duplicates
  static Future<String> generateFullHash(String filePath) async {
    try {
      final file = File(filePath);
      final bytes = await file.readAsBytes();
      return sha1.convert(bytes).toString();
    } catch (e) {
      print('Error generating full hash: $e');
      return '';
    }
  }

  static void dispose() {
    _textRecognizer.close();
  }
}