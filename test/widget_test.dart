import 'package:flutter_test/flutter_test.dart';
import 'package:snap_nadeen/core/filter_presets.dart';
import 'package:snap_nadeen/models/camera_filter.dart';

void main() {
  test('built-in offline presets include Original + 5 color/lighting filters', () {
    expect(FilterPresets.builtInFilters.length, 6);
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
}
