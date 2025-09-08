import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/database.dart';
import '../services/database_service.dart';

// Provider for PDF list with search and filters
final pdfListProvider = FutureProvider<List<PdfFile>>((ref) async {
  final db = DatabaseService.instance;
  
  // Get filter values from other providers
  final searchQuery = ref.watch(searchQueryProvider);
  final sourceFilter = ref.watch(sourceFilterProvider);
  final categoryFilter = ref.watch(categoryFilterProvider);
  
  return await db.searchPdfs(
    query: searchQuery.isEmpty ? null : searchQuery,
    source: sourceFilter,
    category: categoryFilter,
  );
});

// Provider for search query
final searchQueryProvider = StateProvider<String>((ref) => '');

// Provider for source filter
final sourceFilterProvider = StateProvider<String?>((ref) => null);

// Provider for category filter
final categoryFilterProvider = StateProvider<String?>((ref) => null);

// Provider for available sources
final sourcesProvider = FutureProvider<List<String>>((ref) async {
  final db = DatabaseService.instance;
  return await db.getUniqueSources();
});

// Provider for available categories
final categoriesProvider = FutureProvider<List<String>>((ref) async {
  final db = DatabaseService.instance;
  return await db.getUniqueCategories();
});

// Provider for duplicate groups
final duplicatesProvider = FutureProvider<List<List<PdfFile>>>((ref) async {
  final db = DatabaseService.instance;
  return await db.findDuplicates();
});

// Provider for starred PDFs count
final starredCountProvider = FutureProvider<int>((ref) async {
  final db = DatabaseService.instance;
  final starred = await db.searchPdfs(starred: true);
  return starred.length;
});

// Provider for total PDFs count
final totalPdfsProvider = FutureProvider<int>((ref) async {
  final db = DatabaseService.instance;
  final all = await db.searchPdfs();
  return all.length;
});

// Provider for analysis progress
final analysisProgressProvider = FutureProvider<Map<String, int>>((ref) async {
  final db = DatabaseService.instance.database;
  
  final total = await db.customSelect('SELECT COUNT(*) as count FROM pdf_files').getSingle();
  final pending = await db.customSelect(
    'SELECT COUNT(*) as count FROM pdf_files WHERE analysis_state = ?',
    variables: [Variable.withString('pending')]
  ).getSingle();
  final done = await db.customSelect(
    'SELECT COUNT(*) as count FROM pdf_files WHERE analysis_state = ?',
    variables: [Variable.withString('done')]
  ).getSingle();
  final failed = await db.customSelect(
    'SELECT COUNT(*) as count FROM pdf_files WHERE analysis_state IN (?, ?)',
    variables: [Variable.withString('failed'), Variable.withString('failed_ocr')]
  ).getSingle();

  return {
    'total': total.data['count'] as int,
    'pending': pending.data['count'] as int,
    'done': done.data['count'] as int,
    'failed': failed.data['count'] as int,
  };
});

// Provider for chat names for a specific source
final chatNamesProvider = FutureProvider.family<List<String>, String>((ref, source) async {
  final db = DatabaseService.instance;
  return await db.getChatNames(source);
});