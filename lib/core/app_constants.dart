/// Application-wide constants and configuration.
abstract final class AppConstants {
  static const String appName = 'سناب نادين';

  /// Gallery album name used when saving media via `gal`.
  static const String galleryAlbumName = 'Snap Nadeen';

  /// Live GitHub Raw JSON catalog URL for cloud filters.
  static const String defaultCloudCatalogUrl =
      'https://raw.githubusercontent.com/gooprofah-wq/snap-camera-filters/main/filters.json';

  /// Local mock catalog bundled as an asset so the cloud workflow can be tested
  /// immediately before publishing a GitHub repository.
  static const String mockCatalogAssetPath = 'assets/mock/cloud_filters.json';

  /// Directory name inside `getApplicationDocumentsDirectory()` for cached cloud filters.
  static const String filtersCacheDirName = 'cloud_filters_cache';

  /// Maximum video recording duration for a single long-press snap.
  static const Duration maxVideoDuration = Duration(seconds: 60);

  /// SharedPreferences storage keys.
  static const String prefDownloadedFiltersKey = 'downloaded_cloud_filter_ids';
  static const String prefCachedCatalogJsonKey = 'cached_cloud_catalog_json';
  static const String prefCustomCatalogUrlKey = 'custom_cloud_catalog_url';
  static const String prefLastSelectedFilterIdKey = 'last_selected_filter_id';
}
