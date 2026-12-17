import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_constants.dart';
import '../models/music_track.dart';

/// Manages the 3 audio/music sources for Snap Nadeen:
/// 1. Cloud Library hosted on GitHub (`sounds.json` + 15 cached MP3s).
/// 2. Live search over millions of tracks via Deezer Public Search API (no key).
/// 3. Local audio files picked from the user's Android device via `file_picker`.
class MusicService extends ChangeNotifier {
  MusicService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 20),
              ),
            );

  final Dio _dio;
  SharedPreferences? _prefs;
  Directory? _soundsCacheDir;

  final List<MusicTrack> _cloudTracks = [];
  bool _isLoadingCloud = false;
  String? _cloudError;

  List<MusicTrack> get cloudTracks => List.unmodifiable(_cloudTracks);
  bool get isLoadingCloud => _isLoadingCloud;
  String? get cloudError => _cloudError;

  Future<void> _ensureReady() async {
    _prefs ??= await SharedPreferences.getInstance();
    if (_soundsCacheDir == null) {
      final docsDir = await getApplicationDocumentsDirectory();
      _soundsCacheDir = Directory(
        '${docsDir.path}${Platform.pathSeparator}${AppConstants.soundsCacheDirName}',
      );
      if (!await _soundsCacheDir!.exists()) {
        await _soundsCacheDir!.create(recursive: true);
      }
    }
  }

  /// Loads cached GitHub cloud sounds immediately and refreshes from GitHub Raw.
  Future<void> loadCloudTracks({bool forceRefresh = false}) async {
    await _ensureReady();
    if (_isLoadingCloud) return;
    if (_cloudTracks.isNotEmpty && !forceRefresh) return;

    _isLoadingCloud = true;
    _cloudError = null;
    notifyListeners();

    // Restore cached catalog first for instant offline display.
    final cachedRaw = _prefs?.getString(AppConstants.prefCachedSoundsJsonKey);
    if (cachedRaw != null && cachedRaw.isNotEmpty && _cloudTracks.isEmpty) {
      await _parseAndApplyCloudCatalog(cachedRaw);
      notifyListeners();
    }

    try {
      final response = await _dio.get<dynamic>(
        AppConstants.githubSoundsCatalogUrl,
        options: Options(responseType: ResponseType.plain),
      );
      final rawJson = response.data.toString();
      await _prefs?.setString(AppConstants.prefCachedSoundsJsonKey, rawJson);
      await _parseAndApplyCloudCatalog(rawJson);
    } catch (_) {
      if (_cloudTracks.isEmpty) {
        _cloudError = 'تعذر تحميل مكتبة الأصوات السحابية — تحقق من الإنترنت';
      }
    } finally {
      _isLoadingCloud = false;
      notifyListeners();
    }
  }

  Future<void> _parseAndApplyCloudCatalog(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic> || decoded['sounds'] is! List) return;
    final items = decoded['sounds'] as List<dynamic>;

    final parsed = <MusicTrack>[];
    for (final entry in items) {
      if (entry is! Map<String, dynamic>) continue;
      var track = MusicTrack.fromCloudJson(
        entry,
        baseCatalogUrl: AppConstants.githubSoundsCatalogUrl,
      );
      final cachedFile = _cacheFileForTrack(track.id);
      if (await cachedFile.exists() && await cachedFile.length() > 0) {
        track = track.copyWith(localPath: cachedFile.path);
      }
      parsed.add(track);
    }

    _cloudTracks
      ..clear()
      ..addAll(parsed);
  }

  /// Searches Deezer's free public API (`https://api.deezer.com/search?q=...`)
  /// with zero API key, returning 30-second high-quality MP3 previews.
  Future<List<MusicTrack>> searchDeezer(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final response = await _dio.get<dynamic>(
      AppConstants.deezerSearchApiUrl,
      queryParameters: <String, dynamic>{
        'q': trimmed,
        'limit': 25,
      },
    );

    final data = response.data;
    if (data is! Map<String, dynamic> || data['data'] is! List) {
      return const [];
    }

    final results = <MusicTrack>[];
    await _ensureReady();
    for (final item in data['data'] as List<dynamic>) {
      if (item is! Map<String, dynamic>) continue;
      var track = MusicTrack.fromDeezerJson(item);
      if (track.remoteUrl != null && track.remoteUrl!.isNotEmpty) {
        final cached = _cacheFileForTrack(track.id);
        if (await cached.exists() && await cached.length() > 0) {
          track = track.copyWith(localPath: cached.path);
        }
        results.add(track);
      }
    }
    return results;
  }

  /// Opens the native Android file picker for selecting a local audio file.
  Future<MusicTrack?> pickAudioFromDevice() async {
    final picked = await FilePicker.pickFile(
      type: FileType.audio,
    );
    final path = picked?.path;
    if (path == null || path.isEmpty) return null;

    final cleanName = (picked?.name ?? 'ملف صوتي')
        .replaceAll(RegExp(r'\.[^.]+$'), '');

    return MusicTrack(
      id: 'device_${DateTime.now().millisecondsSinceEpoch}',
      title: cleanName,
      artist: 'من ذاكرة الهاتف',
      category: 'الهاتف',
      source: MusicSource.deviceFile,
      durationSeconds: 30,
      localPath: path,
    );
  }

  /// Resolves a fresh playable MP3 URL for [track].
  ///
  /// For zero-storage Deezer trending entries stored by `deezerTrackId` in
  /// `sounds.json`, fetches a fresh 30-second CDN preview URL from Deezer's
  /// public track endpoint so catalog links never expire!
  Future<String?> resolvePlayableRemoteUrl(MusicTrack track) async {
    if (track.deezerTrackId != null) {
      try {
        final response = await _dio.get<dynamic>(
          'https://api.deezer.com/track/${track.deezerTrackId}',
        );
        final data = response.data;
        if (data is Map<String, dynamic>) {
          final fresh = (data['preview'] as String?)?.trim();
          if (fresh != null && fresh.isNotEmpty) {
            return fresh;
          }
        }
      } catch (_) {
        // Fallback to stored URL if available.
      }
    }
    return track.remoteUrl;
  }

  /// Ensures [track] is downloaded to a local MP3 file on disk so both
  /// preview playback and Media3 Transformer muxing work reliably (and Deezer
  /// CDN preview URLs never expire mid-edit).
  Future<String> ensureLocalAudioFile(MusicTrack track) async {
    await _ensureReady();

    if (track.localPath != null && await File(track.localPath!).exists()) {
      return track.localPath!;
    }

    // Persist both GitHub cloud tracks and selected Deezer tracks inside
    // `app_docs/sounds_cache/` so they work offline once downloaded!
    final destFile = _cacheFileForTrack(track.id);
    if (await destFile.exists() && await destFile.length() > 0) {
      _markCloudTrackCached(track.id, destFile.path);
      return destFile.path;
    }

    final remoteUrl = await resolvePlayableRemoteUrl(track);
    if (remoteUrl == null || remoteUrl.isEmpty) {
      throw StateError('No audio URL available for ${track.title}');
    }

    await _dio.download(remoteUrl, destFile.path);
    _markCloudTrackCached(track.id, destFile.path);

    return destFile.path;
  }

  void _markCloudTrackCached(String trackId, String localPath) {
    final idx = _cloudTracks.indexWhere((t) => t.id == trackId);
    if (idx != -1) {
      _cloudTracks[idx] = _cloudTracks[idx].copyWith(localPath: localPath);
      notifyListeners();
    }
  }

  File _cacheFileForTrack(String trackId) {
    final safe = trackId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File(
      '${_soundsCacheDir!.path}${Platform.pathSeparator}$safe.mp3',
    );
  }
}
