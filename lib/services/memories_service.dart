import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/captured_media.dart';

/// Represents a saved photo or video inside `app_docs/memories/`.
class MemoryItem {
  const MemoryItem({
    required this.filePath,
    required this.isVideo,
    required this.createdAt,
  });

  final String filePath;
  final bool isVideo;
  final DateTime createdAt;
}

/// Manages the local in-app Memories album inside `app_docs/memories/`.
class MemoriesService extends ChangeNotifier {
  MemoriesService();

  static const String memoriesDirName = 'memories';

  Directory? _memoriesDir;
  final List<MemoryItem> _items = [];

  List<MemoryItem> get items => List.unmodifiable(_items);

  Future<Directory> _ensureDir() async {
    if (_memoriesDir != null && await _memoriesDir!.exists()) {
      return _memoriesDir!;
    }
    final docsDir = await getApplicationDocumentsDirectory();
    final dir = Directory(
      '${docsDir.path}${Platform.pathSeparator}$memoriesDirName',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _memoriesDir = dir;
    return dir;
  }

  /// Scans `app_docs/memories/` and loads all saved memories newest-first.
  Future<void> loadMemories() async {
    final dir = await _ensureDir();
    final loaded = <MemoryItem>[];

    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final lower = entity.path.toLowerCase();
      final isVideo = lower.endsWith('.mp4') || lower.endsWith('.mov');
      final isImage = lower.endsWith('.png') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.webp');
      if (!isVideo && !isImage) continue;

      final stat = await entity.stat();
      loaded.add(
        MemoryItem(
          filePath: entity.path,
          isVideo: isVideo,
          createdAt: stat.modified,
        ),
      );
    }

    loaded.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _items
      ..clear()
      ..addAll(loaded);
    notifyListeners();
  }

  /// Saves a copy of [media] into `app_docs/memories/` for the in-app album.
  Future<MemoryItem?> saveMemory(CapturedMedia media) async {
    try {
      final src = File(media.filePath);
      if (!await src.exists()) return null;

      final dir = await _ensureDir();
      final ext = _extractExtension(media.filePath, isVideo: media.isVideo);
      final prefix = media.isVideo ? 'MEM_VID' : 'MEM_IMG';
      final ts = DateTime.now().millisecondsSinceEpoch;
      final destPath =
          '${dir.path}${Platform.pathSeparator}${prefix}_$ts.$ext';

      await src.copy(destPath);
      final item = MemoryItem(
        filePath: destPath,
        isVideo: media.isVideo,
        createdAt: DateTime.now(),
      );
      _items.insert(0, item);
      notifyListeners();
      return item;
    } catch (_) {
      return null;
    }
  }

  /// Permanently removes a memory file from `app_docs/memories/`.
  Future<void> deleteMemory(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore file deletion errors.
    }
    _items.removeWhere((m) => m.filePath == filePath);
    notifyListeners();
  }

  String _extractExtension(String path, {required bool isVideo}) {
    final dot = path.lastIndexOf('.');
    if (dot != -1 && dot < path.length - 1) {
      final ext = path.substring(dot + 1).toLowerCase();
      if (ext.length <= 5) return ext;
    }
    return isVideo ? 'mp4' : 'png';
  }
}
