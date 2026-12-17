/// Application-wide constants and configuration.
abstract final class AppConstants {
  static const String appName = 'سناب نادين';

  /// Gallery album name used when saving media via `gal`.
  static const String galleryAlbumName = 'Snap Nadeen';

  /// Local Mock Server URL for real Android devices on the same Wi-Fi network.
  static const String localWifiCatalogUrl =
      'http://192.168.0.101:8000/filters.json';

  /// Local Mock Server URL for the Android Emulator (maps to host 127.0.0.1:8000).
  static const String localEmulatorCatalogUrl =
      'http://10.0.2.2:8000/filters.json';

  /// Live GitHub Raw JSON catalog URL for production cloud filters.
  static const String githubCloudCatalogUrl =
      'https://raw.githubusercontent.com/gooprofah-wq/snap-camera-filters/main/filters.json';

  /// Live GitHub Raw JSON catalog URL for the 15 cloud music & SFX MP3 tracks.
  static const String githubSoundsCatalogUrl =
      'https://raw.githubusercontent.com/gooprofah-wq/snap-camera-filters/main/sounds.json';

  /// Live GitHub Raw JSON catalog URL for the 15 Animal & Accessory AR face stickers.
  static const String githubArFiltersCatalogUrl =
      'https://raw.githubusercontent.com/gooprofah-wq/snap-camera-filters/main/ar_filters.json';

  /// Free Deezer Public Search API endpoint (no API key required; 30s MP3 previews).
  static const String deezerSearchApiUrl = 'https://api.deezer.com/search';

  /// Active default catalog URL (live GitHub Raw JSON catalog with 35 filters).
  static const String defaultCloudCatalogUrl = githubCloudCatalogUrl;

  /// Snap Camera Kit native PlatformView & MethodChannel identifiers.
  static const String snapCameraKitViewType =
      'com.snapnadeen.snap_nadeen/snap_camera_kit_view';
  static const String snapCameraKitChannel =
      'com.snapnadeen.snap_nadeen/snap_camera_kit';
  static const String deviceControlsChannel =
      'com.snapnadeen.snap_nadeen/device_controls';
  static const String mediaMixerChannel =
      'com.snapnadeen.snap_nadeen/media_mixer';

  /// Public Demo Lens Group ID from Snap Camera Kit portal.
  /// (API tokens are injected strictly from gitignored `android/local.properties`.)
  static const String snapDemoLensGroupId =
      'a9258638-d401-4523-89c7-076c9c09b626';

  /// Local mock catalog bundled as an asset so the cloud workflow can be tested
  /// immediately before publishing a GitHub repository.
  static const String mockCatalogAssetPath = 'assets/mock/cloud_filters.json';

  /// Directory name inside `getApplicationDocumentsDirectory()` for cached cloud filters.
  static const String filtersCacheDirName = 'cloud_filters_cache';

  /// Directory name inside `getApplicationDocumentsDirectory()` for cached cloud MP3 sounds.
  static const String soundsCacheDirName = 'cloud_sounds_cache';

  /// Directory name inside `getApplicationDocumentsDirectory()` for cached AR sticker PNGs.
  static const String arStickersCacheDirName = 'cloud_ar_stickers_cache';

  /// Maximum video recording duration for a single long-press snap.
  static const Duration maxVideoDuration = Duration(seconds: 60);

  /// SharedPreferences storage keys.
  static const String prefDownloadedFiltersKey = 'downloaded_cloud_filter_ids';
  static const String prefCachedCatalogJsonKey = 'cached_cloud_catalog_json';
  static const String prefCachedSoundsJsonKey = 'cached_cloud_sounds_json';
  static const String prefCachedArFiltersJsonKey = 'cached_cloud_ar_filters_json';
  static const String prefCustomCatalogUrlKey = 'custom_cloud_catalog_url';
  static const String prefLastSelectedFilterIdKey = 'last_selected_filter_id';
  static const String prefSoundEffectsEnabledKey = 'sound_effects_enabled';
}
