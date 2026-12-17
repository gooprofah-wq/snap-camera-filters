import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_nadeen/core/filter_presets.dart';
import 'package:snap_nadeen/models/ar_sticker_filter.dart';
import 'package:snap_nadeen/models/camera_filter.dart';
import 'package:snap_nadeen/models/music_track.dart';

void main() {
  test('built-in offline presets include Original + 6 color/lighting filters', () {
    expect(FilterPresets.builtInFilters.length, 7);
    expect(FilterPresets.builtInFilters.first.id, FilterPresets.noneId);
    for (final filter in FilterPresets.builtInFilters) {
      expect(filter.isLocal, isTrue);
      expect(filter.isDownloaded, isTrue);
      expect(filter.matrix?.length, 20);
    }
  });

  test('CameraFilter.fromCloudJson parses cloud filter catalog entries', () {
    final filter = CameraFilter.fromCloudJson({
      'id': 'cloud_sunset_dream',
      'name': 'غروب حالم',
      'engineType': 'colorMatrix',
      'icon': 'sunset',
      'sizeKb': 12,
      'previewColors': ['#FF5F6D', '#FFC371'],
      'downloadUrl': 'https://raw.githubusercontent.com/user/repo/main/f.json',
      'matrix': List<double>.filled(20, 0.0),
    });

    expect(filter.id, 'cloud_sunset_dream');
    expect(filter.isCloud, isTrue);
    expect(filter.isDownloaded, isFalse);
    expect(filter.downloadStatus, FilterDownloadStatus.notDownloaded);
    expect(filter.fallbackMatrix?.length, 20);
  });

  test('relative filter and icon paths resolve against GitHub Raw catalog URL', () {
    const catalogUrl =
        'https://raw.githubusercontent.com/gooprofah-wq/snap-camera-filters/main/filters.json';

    final filter = CameraFilter.fromCloudJson(
      {
        'id': 'cloud_custom',
        'name': 'فلتر مخصص',
        'downloadUrl': 'filters/cloud_custom.json',
        'iconUrl': 'icons/cloud_custom.png',
      },
      baseCatalogUrl: catalogUrl,
    );

    expect(
      filter.downloadUrl,
      'https://raw.githubusercontent.com/gooprofah-wq/snap-camera-filters/main/filters/cloud_custom.json',
    );
    expect(
      filter.iconUrl,
      'https://raw.githubusercontent.com/gooprofah-wq/snap-camera-filters/main/icons/cloud_custom.png',
    );
  });

  test('GitHub filters.json catalog contains 200 valid categorized cloud filters', () {
    final catalogFile = File('filters.json');
    expect(catalogFile.existsSync(), isTrue);

    final decoded = jsonDecode(catalogFile.readAsStringSync()) as Map<String, dynamic>;
    final entries = decoded['filters'] as List<dynamic>;
    expect(entries.length, 200);

    for (final raw in entries) {
      final entry = raw as Map<String, dynamic>;
      final id = entry['id'] as String;
      final category = entry['category'] as String?;
      expect(category, isNotNull);
      final relPath = entry['downloadUrl'] as String;
      final payloadFile = File(relPath);
      expect(payloadFile.existsSync(), isTrue, reason: 'Missing $relPath');

      final payload = jsonDecode(payloadFile.readAsStringSync()) as Map<String, dynamic>;
      expect(payload['id'], id);
      expect((payload['matrix'] as List<dynamic>).length, 20);
    }
  });

  test('GitHub sounds.json catalog contains 100 tracks (50 GitHub MP3 + 50 Deezer trending)', () {
    final soundsFile = File('sounds.json');
    expect(soundsFile.existsSync(), isTrue);

    final decoded = jsonDecode(soundsFile.readAsStringSync()) as Map<String, dynamic>;
    final sounds = decoded['sounds'] as List<dynamic>;
    expect(sounds.length, 100);

    var localMp3Count = 0;
    var deezerCount = 0;
    for (final raw in sounds) {
      final entry = raw as Map<String, dynamic>;
      if (entry['deezerTrackId'] != null) {
        deezerCount++;
      } else {
        final id = entry['id'] as String;
        final mp3File = File('sounds/$id.mp3');
        expect(mp3File.existsSync(), isTrue, reason: 'Missing sounds/$id.mp3');
        expect(mp3File.lengthSync(), greaterThan(10000));
        localMp3Count++;
      }
    }
    expect(localMp3Count, 50);
    expect(deezerCount, 50);

    final deezerTrack = MusicTrack.fromDeezerJson({
      'id': 98765,
      'title_short': 'Sample Track',
      'artist': {'name': 'Sample Artist'},
      'album': {'cover_medium': 'https://cdn-images.dzcdn.net/cover.jpg'},
      'preview': 'https://cdnt-preview.dzcdn.net/sample.mp3',
    });
    expect(deezerTrack.source, MusicSource.deezerSearch);
    expect(deezerTrack.durationSeconds, 30);
    expect(deezerTrack.remoteUrl, 'https://cdnt-preview.dzcdn.net/sample.mp3');
  });

  test('GitHub ar_filters.json catalog contains 15 valid animal & accessory stickers', () {
    final arFile = File('ar_filters.json');
    expect(arFile.existsSync(), isTrue);

    final decoded = jsonDecode(arFile.readAsStringSync()) as Map<String, dynamic>;
    final baseUrl = decoded['baseUrl'] as String;
    final items = decoded['filters'] as List<dynamic>;
    expect(items.length, 15);

    for (final raw in items) {
      final entry = raw as Map<String, dynamic>;
      final relPath = entry['imagePath'] as String;
      final pngFile = File(relPath);
      expect(pngFile.existsSync(), isTrue, reason: 'Missing $relPath');
      expect(pngFile.lengthSync(), greaterThan(5000));

      final model = ArStickerFilter.fromJson(entry, baseUrl: baseUrl);
      expect(model.id, isNotEmpty);
      expect(model.name, isNotEmpty);
      expect(model.imageUrl.startsWith('https://raw.githubusercontent.com/'), isTrue);
    }
  });
}
