import 'dart:convert';
import 'dart:io';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_constants.dart';
import '../core/filter_presets.dart';
import '../models/camera_filter.dart';
import 'filter_engine.dart';

/// Hybrid filter manager supporting:
/// 1. Built-in offline color & lighting filters (work immediately with no network).
/// 2. Remote GitHub Raw JSON catalog via [Dio].
/// 3. On-demand download + persistent offline caching via [path_provider] & [SharedPreferences].
/// 4. Decoupled [ArLensBackend] hook for future Snap Camera Kit AR lenses.
class FilterService extends FilterEngine {
  FilterService({
    Dio? dio,
    ArLensBackend? arLensBackend,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 15),
              ),
            ),
        _arLensBackend = arLensBackend ?? NoOpArLensBackend();

  final Dio _dio;
  final ArLensBackend _arLensBackend;

  SharedPreferences? _prefs;
  Directory? _cacheDir;

  final List<CameraFilter> _filters = List<CameraFilter>.from(
    FilterPresets.builtInFilters,
  );
  CameraFilter _activeFilter = FilterPresets.builtInFilters.first;

  bool _isRefreshingCloud = false;
  bool _isUsingMockCatalog = false;
  String? _lastCloudMessage;
  String _catalogUrl = AppConstants.defaultCloudCatalogUrl;
  Set<String> _downloadedIds = <String>{};

  @override
  List<CameraFilter> get filters => List.unmodifiable(_filters);

  @override
  CameraFilter get activeFilter => _activeFilter;

  @override
  AwesomeFilter get activeAwesomeFilter => _activeFilter.toAwesomeFilter();

  @override
  bool get isRefreshingCloud => _isRefreshingCloud;

  @override
  String? get lastCloudMessage => _lastCloudMessage;

  @override
  bool get isUsingMockCatalog => _isUsingMockCatalog;

  @override
  String get catalogUrl => _catalogUrl;

  @override
  int get downloadedCloudCount =>
      _filters.where((f) => f.isCloud && f.isDownloaded).length;

  @override
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    await _arLensBackend.initialize();

    final docsDir = await getApplicationDocumentsDirectory();
    _cacheDir = Directory(
      '${docsDir.path}${Platform.pathSeparator}${AppConstants.filtersCacheDirName}',
    );
    if (!await _cacheDir!.exists()) {
      await _cacheDir!.create(recursive: true);
    }

    _catalogUrl = _prefs?.getString(AppConstants.prefCustomCatalogUrlKey) ??
        AppConstants.defaultCloudCatalogUrl;

    _downloadedIds = (_prefs?.getStringList(
              AppConstants.prefDownloadedFiltersKey,
            ) ??
            const <String>[])
        .toSet();

    // 1. Restore previously cached cloud catalog immediately for offline launch.
    final cachedCatalogRaw = _prefs?.getString(
      AppConstants.prefCachedCatalogJsonKey,
    );
    if (cachedCatalogRaw != null && cachedCatalogRaw.isNotEmpty) {
      await _mergeCloudCatalogJson(cachedCatalogRaw);
    }

    // 2. Restore last selected filter if available locally or cached.
    final lastId = _prefs?.getString(AppConstants.prefLastSelectedFilterIdKey);
    if (lastId != null) {
      final match = _filters.where((f) => f.id == lastId).firstOrNull;
      if (match != null && match.isDownloaded) {
        _activeFilter = match;
      }
    }

    notifyListeners();

    // 3. Refresh cloud catalog asynchronously in the background.
    await refreshCloudFilters();
  }

  @override
  Future<void> refreshCloudFilters() async {
    if (_isRefreshingCloud) return;

    _isRefreshingCloud = true;
    _lastCloudMessage = null;
    notifyListeners();

    try {
      final isPlaceholderUrl = _catalogUrl.contains('YOUR_USERNAME');
      String catalogJsonString;

      if (isPlaceholderUrl) {
        catalogJsonString = await rootBundle.loadString(
          AppConstants.mockCatalogAssetPath,
        );
        _isUsingMockCatalog = true;
        _lastCloudMessage = 'وضع الكتالوج التجريبي (جاهز لرابط السيرفر)';
      } else {
        catalogJsonString = await _fetchCatalogWithLocalFallback();
        _isUsingMockCatalog = false;
        final isLocalServer = _catalogUrl.startsWith('http://');
        _lastCloudMessage = isLocalServer
            ? 'تم الاتصال بالسيرفر المحلي وتحديث الفلاتر'
            : 'تم تحديث الفلاتر السحابية من GitHub';
      }

      await _prefs?.setString(
        AppConstants.prefCachedCatalogJsonKey,
        catalogJsonString,
      );
      await _mergeCloudCatalogJson(catalogJsonString);
    } catch (_) {
      // Fallback gracefully to bundled mock catalog if no cache exists yet.
      final hasCloudEntries = _filters.any((f) => f.isCloud);
      if (!hasCloudEntries) {
        try {
          final mockRaw = await rootBundle.loadString(
            AppConstants.mockCatalogAssetPath,
          );
          _isUsingMockCatalog = true;
          await _mergeCloudCatalogJson(mockRaw);
          _lastCloudMessage = 'تم تحميل الكتالوج المحلي (بدون اتصال)';
        } catch (_) {
          _lastCloudMessage = 'تعذر الاتصال بالسحابة — تعمل الفلاتر المحلية';
        }
      } else {
        _lastCloudMessage = 'تعمل الفلاتر المحفوظة بدون إنترنت';
      }
    } finally {
      _isRefreshingCloud = false;
      notifyListeners();
    }
  }

  Future<String> _fetchCatalogWithLocalFallback() async {
    try {
      final response = await _dio.get<dynamic>(
        _catalogUrl,
        options: Options(responseType: ResponseType.plain),
      );
      return response.data.toString();
    } catch (_) {
      // On Android Emulator, if LAN Wi-Fi IP is blocked by host firewall,
      // transparently retry the emulator host alias (10.0.2.2:8000).
      if (_catalogUrl == AppConstants.localWifiCatalogUrl) {
        final emulatorResponse = await _dio.get<dynamic>(
          AppConstants.localEmulatorCatalogUrl,
          options: Options(responseType: ResponseType.plain),
        );
        _catalogUrl = AppConstants.localEmulatorCatalogUrl;
        return emulatorResponse.data.toString();
      }
      rethrow;
    }
  }

  Future<void> _mergeCloudCatalogJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    final List<dynamic> items;
    if (decoded is Map<String, dynamic> && decoded['filters'] is List) {
      items = decoded['filters'] as List<dynamic>;
    } else if (decoded is List<dynamic>) {
      items = decoded;
    } else {
      return;
    }

    final List<CameraFilter> cloudFilters = [];
    for (final entry in items) {
      if (entry is! Map<String, dynamic>) continue;
      var parsed = CameraFilter.fromCloudJson(
        entry,
        baseCatalogUrl: _catalogUrl,
      );

      final cachedIcon = _iconCacheFileFor(parsed.id);
      if (await cachedIcon.exists()) {
        parsed = parsed.copyWith(localIconPath: cachedIcon.path);
      }

      final cachedFile = _cacheFileFor(parsed.id);
      if (await cachedFile.exists()) {
        final loadedMatrix = await _readMatrixFromCacheFile(cachedFile);
        if (loadedMatrix != null || parsed.isArLens) {
          parsed = parsed.copyWith(
            matrix: loadedMatrix ?? parsed.fallbackMatrix,
            localFilePath: cachedFile.path,
            downloadStatus: FilterDownloadStatus.ready,
            downloadProgress: 1.0,
          );
          _downloadedIds.add(parsed.id);
        }
      } else if (_downloadedIds.contains(parsed.id)) {
        // File was removed externally; mark as not downloaded.
        _downloadedIds.remove(parsed.id);
      }

      cloudFilters.add(parsed);
    }

    await _persistDownloadedIds();

    _filters
      ..clear()
      ..addAll(FilterPresets.builtInFilters)
      ..addAll(cloudFilters);

    // Keep active filter reference synchronized.
    final updatedActive = _filters
        .where((f) => f.id == _activeFilter.id)
        .firstOrNull;
    if (updatedActive != null && updatedActive.isDownloaded) {
      _activeFilter = updatedActive;
    }
  }

  @override
  Future<CameraFilter?> selectFilter(String filterId) async {
    final index = _filters.indexWhere((f) => f.id == filterId);
    if (index == -1) return null;

    var target = _filters[index];

    if (target.isCloud && !target.isDownloaded) {
      final downloaded = await _downloadAndCacheFilter(index);
      if (downloaded == null) return null;
      target = downloaded;
    }

    // Delegate AR lenses cleanly to the AR backend without touching UI code.
    if (target.isArLens && target.lensId != null) {
      await _arLensBackend.applyLens(
        lensId: target.lensId!,
        lensGroupId: target.lensGroupId,
      );
    } else {
      await _arLensBackend.clearLens();
    }

    _activeFilter = target;
    await _prefs?.setString(
      AppConstants.prefLastSelectedFilterIdKey,
      target.id,
    );
    notifyListeners();
    return target;
  }

  Future<CameraFilter?> _downloadAndCacheFilter(int index) async {
    final filter = _filters[index];
    if (filter.downloadStatus == FilterDownloadStatus.downloading) {
      return null;
    }

    _filters[index] = filter.copyWith(
      downloadStatus: FilterDownloadStatus.downloading,
      downloadProgress: 0.08,
    );
    notifyListeners();

    final cacheFile = _cacheFileFor(filter.id);

    try {
      final canDownloadRemote = filter.downloadUrl != null &&
          filter.downloadUrl!.isNotEmpty &&
          !filter.downloadUrl!.contains('YOUR_USERNAME');

      List<double>? resolvedMatrix;

      if (canDownloadRemote) {
        await _dio.download(
          filter.downloadUrl!,
          cacheFile.path,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              final progress = (received / total).clamp(0.05, 0.98);
              _updateFilterProgress(filter.id, progress);
            }
          },
        );
        resolvedMatrix = await _readMatrixFromCacheFile(cacheFile);
      } else {
        // Smooth staged local cache write for mock catalog filters so the user
        // can test real offline caching right away before setting their GitHub repo.
        for (final step in const [0.35, 0.70, 0.95]) {
          await Future<void>.delayed(const Duration(milliseconds: 140));
          _updateFilterProgress(filter.id, step);
        }
        resolvedMatrix = filter.fallbackMatrix;
        final payload = filter.copyWith(matrix: resolvedMatrix).toPayloadJson();
        await cacheFile.writeAsString(jsonEncode(payload));
      }

      if (resolvedMatrix == null && !filter.isArLens) {
        throw const FormatException('Invalid filter matrix payload');
      }

      _downloadedIds.add(filter.id);
      await _persistDownloadedIds();

      final refreshedIndex = _filters.indexWhere((f) => f.id == filter.id);
      if (refreshedIndex == -1) return null;

      // Also cache the filter's remote icon image locally if provided so it works offline.
      String? localIconPath = _filters[refreshedIndex].localIconPath;
      final remoteIconUrl = _filters[refreshedIndex].iconUrl;
      if (remoteIconUrl != null && remoteIconUrl.isNotEmpty) {
        try {
          final iconFile = _iconCacheFileFor(filter.id);
          await _dio.download(remoteIconUrl, iconFile.path);
          localIconPath = iconFile.path;
        } catch (_) {
          // Non-fatal: carousel falls back to vector icon & gradient swatch.
        }
      }

      final readyFilter = _filters[refreshedIndex].copyWith(
        matrix: resolvedMatrix,
        localFilePath: cacheFile.path,
        localIconPath: localIconPath,
        downloadStatus: FilterDownloadStatus.ready,
        downloadProgress: 1.0,
      );
      _filters[refreshedIndex] = readyFilter;
      _lastCloudMessage = 'تم حفظ فلتر "${readyFilter.name}" للعمل بدون إنترنت';
      notifyListeners();
      return readyFilter;
    } catch (_) {
      if (await cacheFile.exists()) {
        await cacheFile.delete();
      }
      final refreshedIndex = _filters.indexWhere((f) => f.id == filter.id);
      if (refreshedIndex != -1) {
        _filters[refreshedIndex] = _filters[refreshedIndex].copyWith(
          downloadStatus: FilterDownloadStatus.error,
          downloadProgress: 0.0,
        );
      }
      _lastCloudMessage = 'فشل تحميل فلتر "${filter.name}"، حاول مجدداً';
      notifyListeners();
      return null;
    }
  }

  void _updateFilterProgress(String filterId, double progress) {
    final idx = _filters.indexWhere((f) => f.id == filterId);
    if (idx == -1) return;
    _filters[idx] = _filters[idx].copyWith(
      downloadStatus: FilterDownloadStatus.downloading,
      downloadProgress: progress,
    );
    notifyListeners();
  }

  Future<List<double>?> _readMatrixFromCacheFile(File file) async {
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['matrix'] is List) {
        final values = (decoded['matrix'] as List<dynamic>)
            .map((e) => (e as num).toDouble())
            .toList();
        if (values.length == 20) return values;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  File _cacheFileFor(String filterId) {
    final safeName = filterId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File(
      '${_cacheDir!.path}${Platform.pathSeparator}$safeName.json',
    );
  }

  File _iconCacheFileFor(String filterId) {
    final safeName = filterId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File(
      '${_cacheDir!.path}${Platform.pathSeparator}${safeName}_icon.img',
    );
  }

  Future<void> _persistDownloadedIds() async {
    await _prefs?.setStringList(
      AppConstants.prefDownloadedFiltersKey,
      _downloadedIds.toList(),
    );
  }

  @override
  Future<void> updateCatalogUrl(String newUrl) async {
    final trimmed = newUrl.trim();
    _catalogUrl =
        trimmed.isEmpty ? AppConstants.defaultCloudCatalogUrl : trimmed;
    await _prefs?.setString(
      AppConstants.prefCustomCatalogUrlKey,
      _catalogUrl,
    );
    notifyListeners();
    await refreshCloudFilters();
  }

  @override
  Future<void> clearCloudCache() async {
    if (_cacheDir != null && await _cacheDir!.exists()) {
      await for (final entity in _cacheDir!.list()) {
        if (entity is File) {
          await entity.delete();
        }
      }
    }

    _downloadedIds.clear();
    await _persistDownloadedIds();

    for (var i = 0; i < _filters.length; i++) {
      final f = _filters[i];
      if (f.isCloud) {
        _filters[i] = CameraFilter(
          id: f.id,
          name: f.name,
          category: f.category,
          source: f.source,
          engineType: f.engineType,
          previewColors: f.previewColors,
          iconName: f.iconName,
          iconUrl: f.iconUrl,
          downloadUrl: f.downloadUrl,
          lensId: f.lensId,
          lensGroupId: f.lensGroupId,
          sizeKb: f.sizeKb,
          downloadStatus: FilterDownloadStatus.notDownloaded,
          downloadProgress: 0.0,
          fallbackMatrix: f.fallbackMatrix,
        );
      }
    }

    if (_activeFilter.isCloud) {
      _activeFilter = FilterPresets.builtInFilters.first;
      await _prefs?.setString(
        AppConstants.prefLastSelectedFilterIdKey,
        _activeFilter.id,
      );
    }

    _lastCloudMessage = 'تم مسح ذاكرة الفلاتر السحابية';
    notifyListeners();
  }

  @override
  Future<int> getCacheSizeBytes() async {
    if (_cacheDir == null || !await _cacheDir!.exists()) return 0;
    var total = 0;
    await for (final entity in _cacheDir!.list()) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
