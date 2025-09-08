import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

part 'database.g.dart';

class PdfFiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get filePath => text().unique()();
  TextColumn get originalName => text()();
  TextColumn get suggestedName => text().nullable()();
  TextColumn get source => text().withDefault(const Constant('Unknown'))();
  TextColumn get category => text().withDefault(const Constant('Uncategorized'))();
  TextColumn get chatType => text().nullable()();
  TextColumn get chatName => text().nullable()();
  IntColumn get confidence => integer().withDefault(const Constant(0))();
  IntColumn get size => integer().withDefault(const Constant(0))();
  TextColumn get sizeText => text().nullable()();
  IntColumn get pages => integer().withDefault(const Constant(0))();
  DateTimeColumn get dateAdded => dateTime().withDefault(currentDateAndTime)();
  TextColumn get contentPreview => text().nullable()();
  TextColumn get hash => text().nullable()();
  BoolColumn get starred => boolean().withDefault(const Constant(false))();
  TextColumn get thumbnailPaths => text().nullable()();
  IntColumn get mtime => integer().nullable()();
  TextColumn get analysisState => text().withDefault(const Constant('pending'))();
}

class Tasks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get taskType => text()();
  TextColumn get filePath => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get errorMessage => text().nullable()();
}

@DriftDatabase(tables: [PdfFiles, Tasks])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 1;

  // PDF Files queries
  Future<List<PdfFile>> getAllPdfs() => select(pdfFiles).get();
  
  Future<List<PdfFile>> getPdfsBySource(String source) =>
      (select(pdfFiles)..where((tbl) => tbl.source.equals(source))).get();
      
  Future<List<PdfFile>> getPdfsByCategory(String category) =>
      (select(pdfFiles)..where((tbl) => tbl.category.equals(category))).get();
      
  Future<List<PdfFile>> searchPdfs(String query) =>
      (select(pdfFiles)..where((tbl) => 
        tbl.originalName.contains(query) | 
        tbl.suggestedName.contains(query) |
        tbl.contentPreview.contains(query))).get();

  Future<int> insertPdf(PdfFilesCompanion pdf) =>
      into(pdfFiles).insert(pdf);

  Future<bool> updatePdf(PdfFilesCompanion pdf) =>
      update(pdfFiles).replace(pdf);

  Future<int> deletePdf(int id) =>
      (delete(pdfFiles)..where((tbl) => tbl.id.equals(id))).go();

  // Tasks queries
  Future<List<Task>> getPendingTasks() =>
      (select(tasks)..where((tbl) => tbl.status.equals('pending'))).get();

  Future<int> insertTask(TasksCompanion task) =>
      into(tasks).insert(task);

  Future<bool> updateTaskStatus(int id, String status, {String? error}) =>
      (update(tasks)..where((tbl) => tbl.id.equals(id)))
        .write(TasksCompanion(
          status: Value(status),
          updatedAt: Value(DateTime.now()),
          errorMessage: Value(error),
        ));
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'pdf_organizer.db'));
    return NativeDatabase.createInBackground(file);
  });
}