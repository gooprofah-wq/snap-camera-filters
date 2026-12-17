import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:material_ui/material_ui.dart';

import '../models/camera_filter.dart';

/// Built-in offline filters bundled inside the app so it works immediately
/// with zero internet connection (Original + 5 curated color & lighting filters).
abstract final class FilterPresets {
  static const String noneId = 'local_none';

  static final List<CameraFilter> builtInFilters = [
    CameraFilter(
      id: noneId,
      name: 'طبيعي',
      source: FilterSource.local,
      previewColors: const [Color(0xFF3A3A44), Color(0xFF1F1F26)],
      iconName: 'none',
      matrix: AwesomeFilter.None.matrix,
    ),
    // 1. Warm golden-hour glow
    const CameraFilter(
      id: 'local_golden_glow',
      name: 'توهج ذهبي',
      source: FilterSource.local,
      previewColors: [Color(0xFFFFB347), Color(0xFFFF6B35)],
      iconName: 'sun',
      matrix: [
        1.15, 0.06, 0.00, 0.0, 12.0,
        0.02, 1.06, 0.00, 0.0, 6.0,
        0.00, 0.00, 0.86, 0.0, -6.0,
        0.00, 0.00, 0.00, 1.0, 0.0,
      ],
    ),
    // 2. Soft dreamy pastel lighting
    const CameraFilter(
      id: 'local_soft_pastel',
      name: 'باستيل ناعم',
      source: FilterSource.local,
      previewColors: [Color(0xFFFFB7C5), Color(0xFFA8D8EA)],
      iconName: 'sparkle',
      matrix: [
        1.04, 0.05, 0.04, 0.0, 16.0,
        0.03, 1.02, 0.05, 0.0, 14.0,
        0.05, 0.04, 1.08, 0.0, 18.0,
        0.00, 0.00, 0.00, 1.0, 0.0,
      ],
    ),
    // 3. Moody cinematic night contrast
    const CameraFilter(
      id: 'local_cinema_night',
      name: 'سينمائي',
      source: FilterSource.local,
      previewColors: [Color(0xFF0F4C75), Color(0xFF1B262C)],
      iconName: 'moon',
      matrix: [
        1.08, 0.00, -0.05, 0.0, -8.0,
        0.00, 1.06, 0.06, 0.0, -4.0,
        -0.02, 0.08, 1.20, 0.0, 6.0,
        0.00, 0.00, 0.00, 1.0, 0.0,
      ],
    ),
    // 4. Punchy vivid colors
    const CameraFilter(
      id: 'local_vivid_pop',
      name: 'ألوان زاهية',
      source: FilterSource.local,
      previewColors: [Color(0xFFFF2E63), Color(0xFF08D9D6)],
      iconName: 'palette',
      matrix: [
        1.26, -0.10, -0.08, 0.0, 4.0,
        -0.08, 1.24, -0.08, 0.0, 4.0,
        -0.08, -0.10, 1.26, 0.0, 4.0,
        0.00, 0.00, 0.00, 1.0, 0.0,
      ],
    ),
    // 5. High-contrast classic monochrome
    const CameraFilter(
      id: 'local_classic_mono',
      name: 'كلاسيكي',
      source: FilterSource.local,
      previewColors: [Color(0xFFE0E0E0), Color(0xFF2B2B2B)],
      iconName: 'contrast',
      matrix: [
        0.36, 0.72, 0.12, 0.0, -14.0,
        0.36, 0.72, 0.12, 0.0, -14.0,
        0.36, 0.72, 0.12, 0.0, -14.0,
        0.00, 0.00, 0.00, 1.0, 0.0,
      ],
    ),
    // 6. Clean luminous portrait glow
    const CameraFilter(
      id: 'local_pure_radiance',
      name: 'إشراقة نقية',
      source: FilterSource.local,
      previewColors: [Color(0xFFFFF3B0), Color(0xFF7BDFF2)],
      iconName: 'sparkles',
      matrix: [
        1.10, 0.04, 0.02, 0.0, 14.0,
        0.02, 1.10, 0.02, 0.0, 12.0,
        0.02, 0.04, 1.12, 0.0, 10.0,
        0.00, 0.00, 0.00, 1.0, 0.0,
      ],
    ),
  ];
}
