import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_constants.dart';
import '../models/ar_sticker_filter.dart';

/// Manages the on-demand GitHub Cloud AR Animal & Accessory Stickers (`ar_filters.json`).
///
/// - Zero stickers are bundled inside the APK.
/// - Catalog metadata is cached locally in `SharedPreferences`.
/// - Individual transparent PNG stickers are downloaded on-demand to
///   `app_docs/cloud_ar_stickers_cache/` only when the user taps them, and work
///   completely offline afterward.
class ArStickerService extends ChangeNotifier {
  ArStickerService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 25),
              ),
            );

  final Dio _dio;
  SharedPreferences? _prefs;
  Directory? _cacheDir;

  List<ArStickerFilter> _stickers = const [];
  ArStickerFilter? _activeSticker;
  bool _isRefreshing = false;
  String? _lastMessage;

  List<ArStickerFilter> get stickers => List.unmodifiable(_stickers);
  ArStickerFilter? get activeSticker => _activeSticker;
  bool get isRefreshing => _isRefreshing;
  String? get lastMessage => _lastMessage;

  int get downloadedCount => _stickers.where((s) => s.isDownloaded).length;

  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    final docsDir = await getApplicationDocumentsDirectory();
    _cacheDir = Directory('${docsDir.path}/${AppConstants.arStickersCacheDirName}');
    if (!await _cacheDir!.exists()) {
      await _cacheDir!.create(recursive: true);
    }

    // Load cached catalog immediately for instant offline UI.
    final cachedJson = _prefs?.getString(AppConstants.prefCachedArFiltersJsonKey);
    if (cachedJson != null && cachedJson.isNotEmpty) {
      await _parseAndApplyCatalog(cachedJson);
    }

    // Refresh silently from GitHub in the background.
    refreshCatalog();
  }

  Future<void> refreshCatalog() async {
    if (_isRefreshing) return;
    _isRefreshing = true;
    notifyListeners();

    try {
      final response = await _dio.get<String>(
        AppConstants.githubArFiltersCatalogUrl,
        options: Options(responseType: ResponseType.plain),
      );
      final body = response.data;
      if (body != null && body.isNotEmpty) {
        await _prefs?.setString(AppConstants.prefCachedArFiltersJsonKey, body);
        await _parseAndApplyCatalog(body);
        _lastMessage = 'تم تحديث ${_stickers.length} فلتر حيوانات وإكسسوارات';
      }
    } catch (_) {
      if (_stickers.isEmpty) {
        _lastMessage = 'تعذر الاتصال بالسحابة حالياً، تحقق من الإنترنت';
      }
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  Future<void> _parseAndApplyCatalog(String rawJson) async {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return;
      final baseUrl = (decoded['baseUrl'] ??
              AppConstants.githubArFiltersCatalogUrl)
          .toString();
      final list = decoded['filters'];
      if (list is! List) return;

      final parsed = <ArStickerFilter>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final sticker = ArStickerFilter.fromJson(item, baseUrl: baseUrl);
          if (sticker.id.isEmpty) continue;
          final file = _fileForSticker(sticker.id);
          final exists = file != null && await file.exists() && await file.length() > 100;
          parsed.add(
            sticker.copyWith(
              localFilePath: exists ? file.path : null,
              isDownloaded: exists,
            ),
          );
        }
      }

      if (parsed.isNotEmpty) {
        _stickers = parsed;
        if (_activeSticker != null) {
          final match = _stickers.where((s) => s.id == _activeSticker!.id);
          _activeSticker = match.isNotEmpty ? match.first : null;
        }
        notifyListeners();
      }
    } catch (_) {
      // Keep previous cached catalog intact if JSON fails to parse.
    }
  }

  File? _fileForSticker(String id) {
    final dir = _cacheDir;
    if (dir == null) return null;
    final safeId = id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return File('${dir.path}/$safeId.png');
  }

  void clearActiveSticker() {
    if (_activeSticker == null) return;
    _activeSticker = null;
    notifyListeners();
  }

  /// Selects a sticker; downloads it on-demand first if not yet cached locally.
  Future<ArStickerFilter?> selectSticker(String id) async {
    final index = _stickers.indexWhere((s) => s.id == id);
    if (index == -1) return null;
    var sticker = _stickers[index];

    if (sticker.isDownloaded && sticker.localFilePath != null) {
      final f = File(sticker.localFilePath!);
      if (await f.exists() && await f.length() > 100) {
        _activeSticker = sticker;
        _lastMessage = 'تم تفعيل ${sticker.name}';
        notifyListeners();
        return sticker;
      }
    }

    if (sticker.isDownloading) return null;

    // Download on-demand from GitHub Raw URL.
    final updated = List<ArStickerFilter>.from(_stickers);
    updated[index] = sticker.copyWith(isDownloading: true);
    _stickers = updated;
    notifyListeners();

    try {
      final targetFile = _fileForSticker(sticker.id);
      if (targetFile == null) return null;
      await _dio.download(sticker.imageUrl, targetFile.path);
      if (!await targetFile.exists() || await targetFile.length() < 100) {
        throw Exception('Downloaded sticker file invalid');
      }

      sticker = sticker.copyWith(
        localFilePath: targetFile.path,
        isDownloaded: true,
        isDownloading: false,
      );
      final doneList = List<ArStickerFilter>.from(_stickers);
      doneList[index] = sticker;
      _stickers = doneList;
      _activeSticker = sticker;
      _lastMessage = 'تم تنزيل وتفعيل ${sticker.name} (يعمل بدون إنترنت الآن)';
      notifyListeners();
      return sticker;
    } catch (_) {
      final failedList = List<ArStickerFilter>.from(_stickers);
      failedList[index] = sticker.copyWith(isDownloading: false);
      _stickers = failedList;
      _lastMessage = 'تعذر تنزيل ${sticker.name}، تأكد من الاتصال بالإنترنت';
      notifyListeners();
      return null;
    }
  }
}
