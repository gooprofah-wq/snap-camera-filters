import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/camera_filter.dart';

/// Horizontal scrollable carousel showing built-in offline filters and cloud
/// filters with download badges, progress rings, and tactile selection haptics.
class FilterCarousel extends StatefulWidget {
  const FilterCarousel({
    super.key,
    required this.filters,
    required this.activeFilterId,
    required this.onSelectFilter,
  });

  final List<CameraFilter> filters;
  final String activeFilterId;
  final ValueChanged<CameraFilter> onSelectFilter;

  @override
  State<FilterCarousel> createState() => _FilterCarouselState();
}

class _FilterCarouselState extends State<FilterCarousel> {
  static const double _itemExtent = 84.0;
  int _lastScrollTickIndex = -1;

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      final index = (notification.metrics.pixels / _itemExtent).round();
      if (index != _lastScrollTickIndex && index >= 0) {
        _lastScrollTickIndex = index;
        HapticFeedback.selectionClick();
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 98,
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          itemCount: widget.filters.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, index) {
            final filter = widget.filters[index];
            final isSelected = filter.id == widget.activeFilterId;
            return _FilterChipItem(
              filter: filter,
              isSelected: isSelected,
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onSelectFilter(filter);
              },
            );
          },
        ),
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.filter,
    required this.isSelected,
    required this.onTap,
  });

  final CameraFilter filter;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDownloading =
        filter.downloadStatus == FilterDownloadStatus.downloading;
    final needsDownload = filter.isCloud && !filter.isDownloaded && !isDownloading;
    final isCloudCached = filter.isCloud && filter.isDownloaded && !isDownloading;
    final hasError = filter.downloadStatus == FilterDownloadStatus.error;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 70,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: isSelected ? 64 : 56,
              height: isSelected ? 64 : 56,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? AppTheme.snapYellow
                      : Colors.white.withValues(alpha: 0.45),
                  width: isSelected ? 2.8 : 1.5,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: AppTheme.snapYellow.withValues(alpha: 0.35),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  // Gradient swatch circle (or cached/remote icon image when provided)
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: filter.previewColors,
                      ),
                    ),
                    child: ClipOval(
                      child: Stack(
                        fit: StackFit.expand,
                        alignment: Alignment.center,
                        children: [
                          if (filter.localIconPath != null)
                            Image.file(
                              File(filter.localIconPath!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            )
                          else if (filter.iconUrl != null)
                            Image.network(
                              filter.iconUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                          Center(
                            child: isDownloading
                                ? SizedBox(
                                    width: 26,
                                    height: 26,
                                    child: CircularProgressIndicator(
                                      value: filter.downloadProgress > 0.05
                                          ? filter.downloadProgress
                                          : null,
                                      strokeWidth: 2.6,
                                      color: Colors.white,
                                      backgroundColor: Colors.black38,
                                    ),
                                  )
                                : (filter.localIconPath == null &&
                                        filter.iconUrl == null)
                                    ? Icon(
                                        _resolveIcon(filter.iconName),
                                        color: Colors.white,
                                        size: isSelected ? 24 : 21,
                                        shadows: const [
                                          Shadow(
                                            color: Colors.black45,
                                            blurRadius: 6,
                                          ),
                                        ],
                                      )
                                    : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Cloud status badge: download icon when uncached, green check (✓) when cached!
                  if (needsDownload)
                    Positioned(
                      bottom: -2,
                      left: -2,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: hasError
                              ? AppTheme.recordRed
                              : const Color(0xEE141418),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.4),
                        ),
                        child: Icon(
                          hasError
                              ? Icons.refresh_rounded
                              : Icons.cloud_download_rounded,
                          color: Colors.white,
                          size: 13,
                        ),
                      ),
                    )
                  else if (isCloudCached)
                    Positioned(
                      bottom: -2,
                      left: -2,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.4),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 13,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              filter.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isSelected ? AppTheme.snapYellow : Colors.white,
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                shadows: const [
                  Shadow(color: Colors.black87, blurRadius: 6),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _resolveIcon(String name) {
    return switch (name) {
      'none' => Icons.block_rounded,
      'sun' => Icons.wb_sunny_rounded,
      'sparkle' || 'sparkles' => Icons.auto_awesome_rounded,
      'moon' => Icons.dark_mode_rounded,
      'palette' => Icons.color_lens_rounded,
      'contrast' => Icons.contrast_rounded,
      'sunset' => Icons.wb_twilight_rounded,
      'snowflake' => Icons.ac_unit_rounded,
      'film' => Icons.movie_filter_rounded,
      'bolt' => Icons.bolt_rounded,
      'flower' => Icons.local_florist_rounded,
      'leaf' => Icons.eco_rounded,
      _ => Icons.filter_vintage_rounded,
    };
  }
}
