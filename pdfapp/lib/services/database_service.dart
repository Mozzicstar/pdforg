import '../models/database.dart';
import 'analyzer_service.dart';
import 'dart:io';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static DatabaseService get instance => _instance;

  AppDatabase? _database;
  AppDatabase get database {
    _database ??= AppDatabase();
    return _database!;
  }

  // Add or update PDF file
  Future<int> addOrUpdatePdf(String filePath) async {
    final file = File(filePath);
    final stat = await file.stat();
    final fileName = file.uri.pathSegments.last;
    
    // Check if file already exists
    final existing = await database.customSelect(
      'SELECT * FROM pdf_files WHERE file_path = ?',
      variables: [Variable.withString(filePath)]
    ).getSingleOrNull();

    if (existing != null) {
      final existingMtime = existing.data['mtime'] as int?;
      if (existingMtime == stat.modified.millisecondsSinceEpoch) {
        return existing.data['id'] as int;
      }
    }

    // Analyze the file
    final source = AnalyzerService.detectSourceFromPath(filePath);
    final (chatType, chatName) = source == 'WhatsApp' 
        ? AnalyzerService.extractWhatsappChatInfo(filePath)
        : ('Unknown', null);

    final companion = PdfFilesCompanion.insert(
      filePath: filePath,
      originalName: fileName,
      source: Value(source),
      chatType: Value(chatType),
      chatName: Value(chatName),
      size: Value(stat.size),
      sizeText: Value(_formatFileSize(stat.size)),
      mtime: Value(stat.modified.millisecondsSinceEpoch),
      dateAdded: Value(stat.modified),
      analysisState: Value('pending'),
    );

    if (existing != null) {
      final updatedCompanion = companion.copyWith(id: Value(existing.data['id'] as int));
      await database.updatePdf(updatedCompanion);
      return existing.data['id'] as int;
    } else {
      return await database.insertPdf(companion);
    }
  }

  // Queue analysis task
  Future<void> queueAnalysisTask(String filePath, String taskType) async {
    final task = TasksCompanion.insert(
      taskType: taskType,
      filePath: filePath,
    );
    await database.insertTask(task);
  }

  // Update analysis results
  Future<void> updateAnalysisResults(int pdfId, {
    String? suggestedName,
    String? category,
    int? confidence,
    int? pages,
    String? contentPreview,
    String? hash,
    String? thumbnailPaths,
    String analysisState = 'done',
  }) async {
    final companion = PdfFilesCompanion(
      id: Value(pdfId),
      suggestedName: Value(suggestedName),
      category: Value(category),
      confidence: Value(confidence),
      pages: Value(pages),
      contentPreview: Value(contentPreview),
      hash: Value(hash),
      thumbnailPaths: Value(thumbnailPaths),
      analysisState: Value(analysisState),
    );

    await database.updatePdf(companion);
  }

  // Search PDFs with filters
  Future<List<PdfFile>> searchPdfs({
    String? query,
    String? source,
    String? category,
    String? chatType,
    bool? starred,
  }) async {
    String sql = 'SELECT * FROM pdf_files WHERE 1=1';
    List<Variable> variables = [];

    if (query != null && query.isNotEmpty) {
      sql += ' AND (original_name LIKE ? OR suggested_name LIKE ? OR content_preview LIKE ?)';
      final searchTerm = '%$query%';
      variables.addAll([
        Variable.withString(searchTerm),
        Variable.withString(searchTerm),
        Variable.withString(searchTerm),
      ]);
    }

    if (source != null) {
      sql += ' AND source = ?';
      variables.add(Variable.withString(source));
    }

    if (category != null) {
      sql += ' AND category = ?';
      variables.add(Variable.withString(category));
    }

    if (chatType != null) {
      sql += ' AND chat_type = ?';
      variables.add(Variable.withString(chatType));
    }

    if (starred != null) {
      sql += ' AND starred = ?';
      variables.add(Variable.withBool(starred));
    }

    sql += ' ORDER BY date_added DESC';

    final results = await database.customSelect(sql, variables: variables).get();
    return results.map((row) => PdfFile(
      id: row.data['id'] as int,
      filePath: row.data['file_path'] as String,
      originalName: row.data['original_name'] as String,
      suggestedName: row.data['suggested_name'] as String?,
      source: row.data['source'] as String,
      category: row.data['category'] as String,
      chatType: row.data['chat_type'] as String?,
      chatName: row.data['chat_name'] as String?,
      confidence: row.data['confidence'] as int,
      size: row.data['size'] as int,
      sizeText: row.data['size_text'] as String?,
      pages: row.data['pages'] as int,
      dateAdded: DateTime.fromMillisecondsSinceEpoch(row.data['date_added'] as int),
      contentPreview: row.data['content_preview'] as String?,
      hash: row.data['hash'] as String?,
      starred: (row.data['starred'] as int) == 1,
      thumbnailPaths: row.data['thumbnail_paths'] as String?,
      mtime: row.data['mtime'] as int?,
      analysisState: row.data['analysis_state'] as String,
    )).toList();
  }

  // Get unique sources for filter
  Future<List<String>> getUniqueSources() async {
    final results = await database.customSelect(
      'SELECT DISTINCT source FROM pdf_files WHERE source IS NOT NULL ORDER BY source'
    ).get();
    return results.map((row) => row.data['source'] as String).toList();
  }

  // Get unique categories for filter
  Future<List<String>> getUniqueCategories() async {
    final results = await database.customSelect(
      'SELECT DISTINCT category FROM pdf_files WHERE category IS NOT NULL ORDER BY category'
    ).get();
    return results.map((row) => row.data['category'] as String).toList();
  }

  // Get chat names for a source
  Future<List<String>> getChatNames(String source) async {
    final results = await database.customSelect(
      'SELECT DISTINCT chat_name FROM pdf_files WHERE source = ? AND chat_name IS NOT NULL ORDER BY chat_name',
      variables: [Variable.withString(source)]
    ).get();
    return results.map((row) => row.data['chat_name'] as String).toList();
  }

  // Find potential duplicates
  Future<List<List<PdfFile>>> findDuplicates() async {
    final results = await database.customSelect(
      '''SELECT hash, COUNT(*) as count 
         FROM pdf_files 
         WHERE hash IS NOT NULL 
         GROUP BY hash 
         HAVING count > 1'''
    ).get();

    List<List<PdfFile>> duplicateGroups = [];

    for (final result in results) {
      final hash = result.data['hash'] as String;
      final duplicates = await database.customSelect(
        'SELECT * FROM pdf_files WHERE hash = ?',
        variables: [Variable.withString(hash)]
      ).get();

      if (duplicates.length > 1) {
        duplicateGroups.add(duplicates.map((row) => PdfFile(
          id: row.data['id'] as int,
          filePath: row.data['file_path'] as String,
          originalName: row.data['original_name'] as String,
          suggestedName: row.data['suggested_name'] as String?,
          source: row.data['source'] as String,
          category: row.data['category'] as String,
          chatType: row.data['chat_type'] as String?,
          chatName: row.data['chat_name'] as String?,
          confidence: row.data['confidence'] as int,
          size: row.data['size'] as int,
          sizeText: row.data['size_text'] as String?,
          pages: row.data['pages'] as int,
          dateAdded: DateTime.fromMillisecondsSinceEpoch(row.data['date_added'] as int),
          contentPreview: row.data['content_preview'] as String?,
          hash: row.data['hash'] as String?,
          starred: (row.data['starred'] as int) == 1,
          thumbnailPaths: row.data['thumbnail_paths'] as String?,
          mtime: row.data['mtime'] as int?,
          analysisState: row.data['analysis_state'] as String,
        )).toList());
      }
    }

    return duplicateGroups;
  }

  // Toggle star status
  Future<void> toggleStar(int pdfId, bool starred) async {
    await database.customUpdate(
      'UPDATE pdf_files SET starred = ? WHERE id = ?',
      variables: [Variable.withBool(starred), Variable.withInt(pdfId)]
    );
  }

  // Delete PDF record
  Future<void> deletePdf(int pdfId) async {
    await database.deletePdf(pdfId);
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  void dispose() {
    _database?.close();
  }
}