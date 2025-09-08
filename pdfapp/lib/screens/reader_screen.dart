import 'package:flutter/material.dart';
import 'package:pdf_render/pdf_render.dart';
import 'package:share_plus/share_plus.dart';
import '../models/database.dart';

class ReaderScreen extends StatefulWidget {
  final PdfFile pdf;

  const ReaderScreen({Key? key, required this.pdf}) : super(key: key);

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  PdfDocument? document;
  PageController pageController = PageController();
  int currentPage = 0;
  int totalPages = 0;
  bool isLoading = true;
  bool showControls = true;
  Map<int, PdfPageImage?> pageCache = {};

  @override
  void initState() {
    super.initState();
    _loadDocument();
  }

  Future<void> _loadDocument() async {
    try {
      document = await PdfDocument.openFile(widget.pdf.filePath);
      totalPages = document!.pageCount;
      setState(() {
        isLoading = false;
      });
      
      // Pre-load first few pages
      _preloadPages();
    } catch (e) {
      setState(() {
        isLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading PDF: $e')),
      );
    }
  }

  Future<void> _preloadPages() async {
    if (document == null) return;
    
    // Pre-load current page and next 2 pages
    for (int i = currentPage; i < currentPage + 3 && i < totalPages; i++) {
      if (!pageCache.containsKey(i)) {
        _loadPage(i);
      }
    }
  }

  Future<void> _loadPage(int pageNumber) async {
    if (document == null || pageCache.containsKey(pageNumber)) return;
    
    try {
      final page = await document!.getPage(pageNumber + 1); // 1-based indexing
      final image = await page.render(
        width: (MediaQuery.of(context).size.width * 2).toInt(),
        height: (MediaQuery.of(context).size.height * 2).toInt(),
        format: PdfPageFormat.jpeg,
      );
      
      setState(() {
        pageCache[pageNumber] = image;
      });
      
      page.close();
    } catch (e) {
      print('Error loading page $pageNumber: $e');
    }
  }

  void _onPageChanged(int page) {
    setState(() {
      currentPage = page;
    });
    
    // Load upcoming pages
    _preloadPages();
    
    // Clean up old pages (keep only 5 pages in cache)
    if (pageCache.length > 5) {
      final keysToRemove = pageCache.keys
          .where((key) => (key - currentPage).abs() > 2)
          .toList();
      for (final key in keysToRemove) {
        pageCache.remove(key);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: showControls ? AppBar(
        backgroundColor: Colors.black.withOpacity(0.7),
        title: Text(
          widget.pdf.suggestedName ?? widget.pdf.originalName,
          style: TextStyle(color: Colors.white),
        ),
        iconTheme: IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: Icon(Icons.share),
            onPressed: _sharePdf,
          ),
          PopupMenuButton(
            icon: Icon(Icons.more_vert),
            itemBuilder: (context) => [
              PopupMenuItem(
                child: Text('Go to page'),
                onTap: _showPageDialog,
              ),
              PopupMenuItem(
                child: Text('Rename'),
                onTap: _showRenameDialog,
              ),
            ],
          ),
        ],
      ) : null,
      body: isLoading
          ? Center(child: CircularProgressIndicator(color: Colors.white))
          : GestureDetector(
              onTap: () {
                setState(() {
                  showControls = !showControls;
                });
              },
              child: Stack(
                children: [
                  PageView.builder(
                    controller: pageController,
                    onPageChanged: _onPageChanged,
                    itemCount: totalPages,
                    itemBuilder: (context, index) {
                      return InteractiveViewer(
                        minScale: 0.5,
                        maxScale: 4.0,
                        child: Center(
                          child: _buildPage(index),
                        ),
                      );
                    },
                  ),
                  
                  // Page indicator
                  if (showControls)
                    Positioned(
                      bottom: 50,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        margin: EdgeInsets.symmetric(horizontal: 32),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              icon: Icon(Icons.chevron_left, color: Colors.white),
                              onPressed: currentPage > 0
                                  ? () => pageController.previousPage(
                                      duration: Duration(milliseconds: 300),
                                      curve: Curves.easeInOut,
                                    )
                                  : null,
                            ),
                            Text(
                              '${currentPage + 1} / $totalPages',
                              style: TextStyle(color: Colors.white, fontSize: 16),
                            ),
                            IconButton(
                              icon: Icon(Icons.chevron_right, color: Colors.white),
                              onPressed: currentPage < totalPages - 1
                                  ? () => pageController.nextPage(
                                      duration: Duration(milliseconds: 300),
                                      curve: Curves.easeInOut,
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildPage(int pageNumber) {
    final cachedImage = pageCache[pageNumber];
    
    if (cachedImage != null) {
      return Image.memory(
        cachedImage.bytes,
        fit: BoxFit.contain,
      );
    } else {
      // Load page if not cached
      _loadPage(pageNumber);
      return Container(
        width: double.infinity,
        height: double.infinity,
        color: Colors.white,
        child: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }
  }

  void _showPageDialog() {
    showDialog(
      context: context,
      builder: (context) {
        final controller = TextEditingController(
          text: (currentPage + 1).toString(),
        );
        
        return AlertDialog(
          title: Text('Go to Page'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Page number (1-$totalPages)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final pageNum = int.tryParse(controller.text);
                if (pageNum != null && pageNum >= 1 && pageNum <= totalPages) {
                  pageController.animateToPage(
                    pageNum - 1,
                    duration: Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                  Navigator.pop(context);
                }
              },
              child: Text('Go'),
            ),
          ],
        );
      },
    );
  }

  void _showRenameDialog() {
    final controller = TextEditingController(
      text: widget.pdf.suggestedName ?? widget.pdf.originalName,
    );
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Rename PDF'),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: 'New name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              // TODO: Implement rename functionality
              Navigator.pop(context);
            },
            child: Text('Rename'),
          ),
        ],
      ),
    );
  }

  void _sharePdf() {
    Share.shareXFiles([XFile(widget.pdf.filePath)]);
  }

  @override
  void dispose() {
    document?.dispose();
    pageController.dispose();
    pageCache.clear();
    super.dispose();
  }
}