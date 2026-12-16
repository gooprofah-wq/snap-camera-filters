import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:flutter/foundation.dart';

import '../models/camera_filter.dart';

/// Abstraction layer for filter providers and rendering engines.
///
/// UI widgets depend on this contract rather than concrete camera or AR SDKs,
/// allowing Snap Camera Kit AR lenses to be plugged in later without rewriting
/// the camera screen or carousel.
abstract class FilterEngine extends ChangeNotifier {
  /// All currently available filters (local offline presets + cloud catalog).
  List<CameraFilter> get filters;

  /// Currently active filter applied to the camera preview.
  CameraFilter get activeFilter;

  /// Active [AwesomeFilter] ready to pass into `CameraState.setFilter`.
  AwesomeFilter get activeAwesomeFilter;

  /// Whether the remote GitHub catalog is currently being fetched.
  bool get isRefreshingCloud;

  /// Non-null when the last cloud sync failed (useful for subtle status hints).
  String? get lastCloudMessage;

  /// Whether the active catalog comes from the bundled mock JSON instead of a
  /// live GitHub Raw URL.
  bool get isUsingMockCatalog;

  /// Active GitHub Raw catalog URL.
  String get catalogUrl;

  /// Number of cloud filters currently cached on disk for offline use.
  int get downloadedCloudCount;

  /// Loads built-in presets, restores offline cached filters, and triggers a
  /// background refresh of the cloud catalog.
  Future<void> initialize();

  /// Fetches the latest filter catalog from GitHub Raw URL (or falls back to
  /// cached/mock catalog when offline or unconfigured).
  Future<void> refreshCloudFilters();

  /// Selects a filter by [filterId]. If it is an uncached cloud filter, this
  /// downloads and caches it first before activating it.
  ///
  /// Returns the activated [CameraFilter] on success, or `null` if download failed.
  Future<CameraFilter?> selectFilter(String filterId);

  /// Updates the GitHub Raw catalog URL at runtime and refreshes the catalog.
  Future<void> updateCatalogUrl(String newUrl);

  /// Clears all locally cached cloud filter files from disk.
  Future<void> clearCloudCache();

  /// Calculates total disk usage (in bytes) of cached cloud filters.
  Future<int> getCacheSizeBytes();
}

/// Hook interface for future Snap Camera Kit integration.
///
/// To enable Snap Camera Kit AR lenses later:
/// 1. Implement [ArLensBackend] wrapping the Snap Camera Kit platform channel/SDK.
/// 2. Inject your implementation into `FilterService(arLensBackend: SnapCameraKitBackend())`.
/// 3. Add entries with `"engineType": "arLens"` and `"lensId"` to your GitHub JSON catalog.
abstract class ArLensBackend {
  Future<void> initialize();
  Future<bool> applyLens({required String lensId, String? lensGroupId});
  Future<void> clearLens();
}

/// Default no-op implementation used until Snap Camera Kit is integrated.
class NoOpArLensBackend implements ArLensBackend {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> applyLens({required String lensId, String? lensGroupId}) async {
    return false;
  }

  @override
  Future<void> clearLens() async {}
}
