import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/database.dart';
import '../providers/pdf_provider.dart';
import '../services/database_service.dart';

class DuplicatesScreen extends ConsumerStatefulWidget {
  @override
  ConsumerState<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends ConsumerState<DuplicatesScreen> {
  Map<int, Set<int>> selectedFiles = {}; // Group index -> Set of file IDs
  bool isDeleting = false;

  @override
  Widget build(BuildContext context) {
    final duplicatesAsync = ref.watch(duplicatesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text('Duplicate Files'),
        actions: [
          if (selectedFiles.isNotEmpty)
            IconButton(
              icon: Icon(Icons.delete),
              onPressed: isDeleting ? null : _deleteSelected,
            ),
        ],
      ),
      body: duplicatesAsync.when(
        data: (duplicateGroups) => duplicateGroups.isEmpty
            ? _buildEmptyState()
            : ListView.builder(
                padding: EdgeInsets.all(16),
                itemCount: duplicateGroups.length,
                itemBuilder: (context, groupIndex) =>
                    _buildDuplicateGroup(groupIndex, duplicateGroups[groupIndex]),
              ),
        loading: () => Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error, size: 64, color: Colors.red),
              SizedBox(height: 16),
              Text('Error loading duplicates: $error'),
            ],
          ),
        ),
      ),
      bottomNavigationBar: selectedFiles.isNotEmpty
          ? Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context).dividerColor,
                    width: 1,
                  ),
                ),
              ),
              child: SafeArea(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_getTotalSelectedCount()} files selected',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _selectAllInGroup(groupIndex, duplicates),
                  child: Text(selectedInGroup.length == duplicates.length - 1 
                      ? 'Deselect All' 
                      : 'Select All but Newest'),
                ),
              ],
            ),
          ),
          
          // Show file size and estimated space savings
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'File size: ${duplicates.first.sizeText} • '
              'Space wasted: ${_calculateWastedSpace(duplicates)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Colors.grey[600],
              ),
            ),
          ),
          
          SizedBox(height: 8),
          
          // List of duplicate files
          ...duplicates.asMap().entries.map((entry) {
            final index = entry.key;
            final pdf = entry.value;
            final isSelected = selectedInGroup.contains(pdf.id);
            final isNewest = _isNewestFile(pdf, duplicates);
            
            return CheckboxListTile(
              value: isSelected,
              onChanged: (selected) => _toggleSelection(groupIndex, pdf.id, selected ?? false),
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
                  Text(
                    'Modified: ${_formatDate(pdf.dateAdded)}',
                    style: TextStyle(
                      color: isNewest ? Colors.green : Colors.grey[600],
                      fontWeight: isNewest ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ],
              ),
              secondary: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.picture_as_pdf,
                    color: isNewest ? Colors.green : Colors.grey,
                  ),
                  if (isNewest)
                    Text(
                      'Newest',
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.green,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                ],
              ),
              controlAffinity: ListTileControlAffinity.leading,
            );
          }).toList(),
          
          SizedBox(height: 8),
        ],
      ),
    );
  }

  void _toggleSelection(int groupIndex, int fileId, bool selected) {
    setState(() {
      if (!selectedFiles.containsKey(groupIndex)) {
        selectedFiles[groupIndex] = <int>{};
      }
      
      if (selected) {
        selectedFiles[groupIndex]!.add(fileId);
      } else {
        selectedFiles[groupIndex]!.remove(fileId);
        
        if (selectedFiles[groupIndex]!.isEmpty) {
          selectedFiles.remove(groupIndex);
        }
      }
    });
  }

  void _selectAllInGroup(int groupIndex, List<PdfFile> duplicates) {
    setState(() {
      final selectedInGroup = selectedFiles[groupIndex] ?? <int>{};
      
      if (selectedInGroup.length == duplicates.length - 1) {
        // Deselect all
        selectedFiles.remove(groupIndex);
      } else {
        // Select all but the newest file
        final newest = _getNewestFile(duplicates);
        selectedFiles[groupIndex] = duplicates
            .where((pdf) => pdf.id != newest.id)
            .map((pdf) => pdf.id)
            .toSet();
      }
    });
  }

  bool _isNewestFile(PdfFile pdf, List<PdfFile> duplicates) {
    final newest = _getNewestFile(duplicates);
    return pdf.id == newest.id;
  }

  PdfFile _getNewestFile(List<PdfFile> duplicates) {
    return duplicates.reduce((a, b) => 
        a.dateAdded.isAfter(b.dateAdded) ? a : b);
  }

  String _calculateWastedSpace(List<PdfFile> duplicates) {
    final fileSize = duplicates.first.size;
    final wastedBytes = fileSize * (duplicates.length - 1);
    
    if (wastedBytes < 1024 * 1024) {
      return '${(wastedBytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(wastedBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }

  int _getTotalSelectedCount() {
    return selectedFiles.values.fold(0, (sum, set) => sum + set.length);
  }

  Future<void> _deleteSelected() async {
    if (selectedFiles.isEmpty) return;

    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete Duplicate Files'),
        content: Text(
          'Are you sure you want to delete ${_getTotalSelectedCount()} duplicate files? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => isDeleting = true);

    try {
      final db = DatabaseService.instance;
      int deletedCount = 0;

      // Delete selected files from each group
      for (final entry in selectedFiles.entries) {
        final groupIndex = entry.key;
        final fileIds = entry.value;

        for (final fileId in fileIds) {
          await db.deletePdf(fileId);
          deletedCount++;
        }
      }

      // Clear selection
      setState(() {
        selectedFiles.clear();
        isDeleting = false;
      });

      // Refresh the duplicates list
      ref.refresh(duplicatesProvider);

      // Show success message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Deleted $deletedCount duplicate files'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      setState(() => isDeleting = false);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error deleting files: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}of(context).textTheme.bodyLarge,
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: isDeleting ? null : _deleteSelected,
                      icon: isDeleting
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(Icons.delete),
                      label: Text('Delete'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.content_copy,
            size: 64,
            color: Colors.grey[400],
          ),
          SizedBox(height: 16),
          Text(
            'No Duplicates Found',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          SizedBox(height: 8),
          Text(
            'Great! All your PDFs are unique.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Colors.grey[600],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDuplicateGroup(int groupIndex, List<PdfFile> duplicates) {
    final selectedInGroup = selectedFiles[groupIndex] ?? <int>{};
    
    return Card(
      margin: EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.content_copy, color: Colors.orange),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Duplicate Group ${groupIndex + 1} (${duplicates.length} files)',
                    style: Theme.