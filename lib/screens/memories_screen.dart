import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/captured_media.dart';
import '../services/filter_engine.dart';
import '../services/media_storage_service.dart';
import '../services/memories_service.dart';
import '../services/music_service.dart';
import '../services/sound_service.dart';
import 'preview_screen.dart';

/// Local Memories Album (`app_docs/memories/`) displaying lightweight decoded
/// thumbnails (`cacheWidth: 320`) to prevent OutOfMemory (OOM) on large albums.
class MemoriesScreen extends StatefulWidget {
  const MemoriesScreen({
    super.key,
    required this.memoriesService,
    required this.storageService,
    required this.filterEngine,
    required this.soundService,
    required this.musicService,
  });

  final MemoriesService memoriesService;
  final MediaStorageService storageService;
  final FilterEngine filterEngine;
  final SoundService soundService;
  final MusicService musicService;

  @override
  State<MemoriesScreen> createState() => _MemoriesScreenState();
}

class _MemoriesScreenState extends State<MemoriesScreen> {
  @override
  void initState() {
    super.initState();
    widget.memoriesService.loadMemories();
  }

  Future<void> _openMemory(MemoryItem item) async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PreviewScreen(
          media: CapturedMedia(
            filePath: item.filePath,
            isVideo: item.isVideo,
            capturedAt: item.createdAt,
            isTemporary: false,
          ),
          storageService: widget.storageService,
          filterEngine: widget.filterEngine,
          soundService: widget.soundService,
          memoriesService: widget.memoriesService,
          musicService: widget.musicService,
        ),
      ),
    );
  }

  Future<void> _confirmDelete(MemoryItem item) async {
    HapticFeedback.mediumImpact();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF181820),
          title: const Text(
            'حذف الذكرى؟',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
          content: const Text(
            'سيتم حذف هذه النسخة من ألبوم الذكريات داخل التطبيق فقط.',
            style: TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.recordRed,
                foregroundColor: Colors.white,
              ),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );

    if (confirm == true) {
      await widget.memoriesService.deleteMemory(item.filePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text(
            'ذكرياتي',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
        ),
        body: AnimatedBuilder(
          animation: widget.memoriesService,
          builder: (context, _) {
            final items = widget.memoriesService.items;
            if (items.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.collections_bookmark_outlined,
                        size: 64,
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'لا توجد ذكريات محفوظة بعد',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'كل صورة أو فيديو تحفظه من شاشة المعاينة سيُحفظ هنا تلقائياً بجودة عالية.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return GridView.builder(
              padding: const EdgeInsets.all(6),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
                childAspectRatio: 0.72,
              ),
              itemCount: items.length,
              itemBuilder: (_, index) {
                final item = items[index];
                return GestureDetector(
                  onTap: () => _openMemory(item),
                  onLongPress: () => _confirmDelete(item),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: item.isVideo
                        ? _VideoMemoryTile(item: item)
                        : Image.file(
                            File(item.filePath),
                            fit: BoxFit.cover,
                            // Lightweight thumbnail decode prevents OOM on large albums!
                            cacheWidth: 320,
                            filterQuality: FilterQuality.low,
                            errorBuilder: (_, _, _) => Container(
                              color: const Color(0xFF1E1E26),
                              child: const Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white38,
                              ),
                            ),
                          ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _VideoMemoryTile extends StatelessWidget {
  const _VideoMemoryTile({required this.item});

  final MemoryItem item;

  @override
  Widget build(BuildContext context) {
    final dateLabel = '${item.createdAt.day}/${item.createdAt.month}';
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B1749), Color(0xFF14141C)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Center(
            child: Icon(
              Icons.play_circle_fill_rounded,
              color: AppTheme.snapYellow,
              size: 40,
            ),
          ),
          Positioned(
            bottom: 6,
            left: 6,
            right: 6,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Icon(
                  Icons.videocam_rounded,
                  color: Colors.white70,
                  size: 15,
                ),
                Text(
                  dateLabel,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
