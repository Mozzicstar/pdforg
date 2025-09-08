import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/database.dart';
import '../services/database_service.dart';
import '../providers/pdf_provider.dart';
import 'reader_screen.dart';
import 'duplicates_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  String? selectedSource;
  String? selectedCategory;
  bool isScanning = false;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
  }

  Future<void> _requestPermissions() async {
    await Permission.storage.request();
    await Permission.manageExternalStorage.request();
  }

  Future<void> _scanFiles() async {
    setState(() => isScanning = true);
    
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (result != null) {
        for (String? path in result.paths) {
          if (path != null) {
            await DatabaseService.instance.addOrUpdatePdf(path);
            await DatabaseService.instance.queueAnalysisTask(path, 'analyze');
          }
        }
        ref.refresh(pdfListProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added ${result.files.length} PDFs')),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error scanning files: $e')),
      );
    } finally {
      setState(() => isScanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pdfsAsync = ref.watch(pdfListProvider);
    final sources = ref.watch(sourcesProvider);
    final categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text('PDF Organizer'),
        actions: [
          IconButton(
            icon: Icon(Icons.content_copy),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => DuplicatesScreen()),
            ),
          ),
          IconButton(
            icon: Icon(Icons.settings),
            onPressed: () {}, // TODO: Settings screen
          ),
        ],
      ),
      body: Column(
        children: [
          // Search bar
          Padding(
            padding: EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search PDFs...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          ref.refresh(pdfListProvider);
                        },
                      )
                    : null,
              ),
              onChanged: (value) => ref.refresh(pdfListProvider),
            ),
          ),
          
          // Filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                // Source filter
                sources.when(
                  data: (sourceList) => ChoiceChip(
                    label: Text(selectedSource ?? 'All Sources'),
                    selected: selectedSource != null,
                    onSelected: (selected) => _showSourcePicker(sourceList),
                  ),
                  loading: () => SizedBox.shrink(),
                  error: (_, __) => SizedBox.shrink(),
                ),
                SizedBox(width: 8),
                
                // Category filter
                categories.when(
                  data: (categoryList) => ChoiceChip(
                    label: Text(selectedCategory ?? 'All Categories'),
                    selected: selectedCategory != null,
                    onSelected: (selected) => _showCategoryPicker(categoryList),
                  ),
                  loading: () => SizedBox.shrink(),
                  error: (_, __) => SizedBox.shrink(),
                ),
              ],
            ),
          ),
          
          SizedBox(height: 16),
          
          // PDF list
          Expanded(
            child: pdfsAsync.when(
              data: (pdfs) => pdfs.isEmpty
                  ? _buildEmptyState()
                  : ListView.builder(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      itemCount: pdfs.length,
                      itemBuilder: (context, index) => _buildPdfCard(pdfs[index]),
                    ),
              loading: () => Center(child: CircularProgressIndicator()),
              error: (error, stack) => Center(
                child: Text('Error: $error'),
              ),
            ),
          ),
        ],
      ),
      
      floatingActionButton: FloatingActionButton(
        onPressed: isScanning ? null : _scanFiles,
        child: isScanning 
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Icons.add),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.picture_as_pdf, size: 64, color: Colors.grey),
          SizedBox(height: 16),
          Text(
            'No PDFs found',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          SizedBox(height: 8),
          Text(
            'Tap the + button to add PDFs',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Colors.grey[600],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPdfCard(PdfFile pdf) {
    return Card(
      margin: EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: _buildThumbnail(pdf),
        title: Text(
          pdf.suggestedName ?? pdf.originalName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${pdf.source} • ${pdf.category}'),
            if (pdf.chatName != null) 
              Text('${pdf.chatType} • ${pdf.chatName}'),
            Text('${pdf.sizeText} • ${pdf.pages} pages'),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(
                pdf.starred ? Icons.star : Icons.star_border,
                color: pdf.starred ? Colors.amber : null,
              ),
              onPressed: () => _toggleStar(pdf),
            ),
            PopupMenuButton(
              itemBuilder: (context) => [
                PopupMenuItem(
                  child: Text('Open'),
                  onTap: () => _openPdf(pdf),
                ),
                PopupMenuItem(
                  child: Text('Rename'),
                  onTap: () => _renamePdf(pdf),
                ),
                PopupMenuItem(
                  child: Text('Share'),
                  onTap: () => _sharePdf(pdf),
                ),
                PopupMenuItem(
                  child: Text('Delete'),
                  onTap: () => _deletePdf(pdf),
                ),
              ],
            ),
          ],
        ),
        onTap: () => _openPdf(pdf),
      ),
    );
  }

  Widget _buildThumbnail(PdfFile pdf) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.red[100],
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(Icons.picture_as_pdf, color: Colors.red[800]),
    );
  }

  void _showSourcePicker(List<String> sources) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Select Source'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('All Sources'),
              onTap: () {
                setState(() => selectedSource = null);
                Navigator.pop(context);
                ref.refresh(pdfListProvider);
              },
            ),
            ...sources.map((source) => ListTile(
              title: Text(source),
              onTap: () {
                setState(() => selectedSource = source);
                Navigator.pop(context);
                ref.refresh(pdfListProvider);
              },
            )),
          ],
        ),
      ),
    );
  }

  void _showCategoryPicker(List<String> categories) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Select Category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('All Categories'),
              onTap: () {
                setState(() => selectedCategory = null);
                Navigator.pop(context);
                ref.refresh(pdfListProvider);
              },
            ),
            ...categories.map((category) => ListTile(
              title: Text(category),
              onTap: () {
                setState(() => selectedCategory = category);
                Navigator.pop(context);
                ref.refresh(pdfListProvider);
              },
            )),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleStar(PdfFile pdf) async {
    await DatabaseService.instance.toggleStar(pdf.id, !pdf.starred);
    ref.refresh(pdfListProvider);
  }

  void _openPdf(PdfFile pdf) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ReaderScreen(pdf: pdf),
      ),
    );
  }

  void _renamePdf(PdfFile pdf) {
    // TODO: Implement rename dialog
  }

  void _sharePdf(PdfFile pdf) {
    // TODO: Implement share functionality
  }

  Future<void> _deletePdf(PdfFile pdf) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete PDF'),
        content: Text('Are you sure you want to delete this PDF?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await DatabaseService.instance.deletePdf(pdf.id);
      ref.refresh(pdfListProvider);
    }
  }
}