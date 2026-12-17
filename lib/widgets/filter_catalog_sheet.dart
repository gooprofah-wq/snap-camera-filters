import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/camera_filter.dart';
import '../services/filter_engine.dart';

/// Searchable, categorized browser for the 200+ on-demand cloud & offline
/// color/lighting/beauty filters.
///
/// Displays a cloud-download icon for uncached cloud filters and a green
/// checkmark (✓) for filters already downloaded to the phone's offline cache.
class FilterCatalogSheet extends StatefulWidget {
  const FilterCatalogSheet({
    super.key,
    required this.filterEngine,
    required this.activeFilterId,
    required this.onSelectFilter,
  });

  final FilterEngine filterEngine;
  final String activeFilterId;
  final Future<void> Function(CameraFilter filter) onSelectFilter;

  @override
  State<FilterCatalogSheet> createState() => _FilterCatalogSheetState();
}

class _FilterCatalogSheetState extends State<FilterCatalogSheet> {
  static const List<String> _categories = [
    'الكل',
    'مدمجة',
    'سيلفي',
    'سينمائي',
    'دافئ',
    'بارد',
    'كلاسيكي',
    'ليلي',
    'أبيض وأسود',
  ];

  final TextEditingController _searchController = TextEditingController();
  String _selectedCategory = 'الكل';
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sheetHeight = MediaQuery.of(context).size.height * 0.78;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AnimatedBuilder(
        animation: widget.filterEngine,
        builder: (context, _) {
          final allFilters = widget.filterEngine.filters;
          final filtered = allFilters.where((f) {
            final matchesCat = _selectedCategory == 'الكل' ||
                (_selectedCategory == 'مدمجة'
                    ? f.isLocal
                    : f.category == _selectedCategory);
            final matchesQuery = _query.isEmpty ||
                f.name.toLowerCase().contains(_query) ||
                f.category.toLowerCase().contains(_query);
            return matchesCat && matchesQuery;
          }).toList();

          final downloadedCount = widget.filterEngine.downloadedCloudCount;

          return Container(
            height: sheetHeight,
            decoration: const BoxDecoration(
              color: Color(0xF7141418),
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(top: BorderSide(color: AppTheme.glassBorder)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'مكتبة الفلاتر (${allFilters.length})',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF16A34A).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF22C55E),
                                size: 14,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'محمّل: $downloadedCount',
                                style: const TextStyle(
                                  color: Color(0xFF4ADE80),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Search field
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) =>
                          setState(() => _query = v.trim().toLowerCase()),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'ابحث في 200+ فلتر (سيلفي، سينمائي، غروب...)',
                        hintStyle: const TextStyle(
                          color: Colors.white38,
                          fontSize: 13,
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: AppTheme.snapYellow,
                        ),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white54,
                                ),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.08),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Category filter chips
                  SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      itemCount: _categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final cat = _categories[idx];
                        final selected = cat == _selectedCategory;
                        return ChoiceChip(
                          label: Text(
                            cat,
                            style: TextStyle(
                              color: selected ? Colors.black : Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          selected: selected,
                          selectedColor: AppTheme.snapYellow,
                          backgroundColor: Colors.white.withValues(alpha: 0.08),
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedCategory = cat);
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Filter Grid
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                              'لا توجد فلاتر مطابقة لبحثك',
                              style: TextStyle(color: Colors.white54),
                            ),
                          )
                        : GridView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 10,
                              childAspectRatio: 0.92,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final filter = filtered[idx];
                              final isActive = filter.id ==
                                  widget.filterEngine.activeFilter.id;
                              final isDownloading = filter.downloadStatus ==
                                  FilterDownloadStatus.downloading;
                              final needsDownload = filter.isCloud &&
                                  !filter.isDownloaded &&
                                  !isDownloading;
                              final isCachedCloud = filter.isCloud &&
                                  filter.isDownloaded &&
                                  !isDownloading;

                              return GestureDetector(
                                onTap: () async {
                                  HapticFeedback.selectionClick();
                                  await widget.onSelectFilter(filter);
                                  if (context.mounted) {
                                    Navigator.of(context).pop();
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isActive
                                        ? AppTheme.snapYellow
                                            .withValues(alpha: 0.14)
                                        : Colors.white.withValues(alpha: 0.05),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: isActive
                                          ? AppTheme.snapYellow
                                          : Colors.white12,
                                      width: isActive ? 1.8 : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Stack(
                                        clipBehavior: Clip.none,
                                        alignment: Alignment.center,
                                        children: [
                                          Container(
                                            width: 52,
                                            height: 52,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              gradient: LinearGradient(
                                                begin: Alignment.topLeft,
                                                end: Alignment.bottomRight,
                                                colors: filter.previewColors,
                                              ),
                                              border: Border.all(
                                                color: Colors.white38,
                                                width: 1.5,
                                              ),
                                            ),
                                            child: Center(
                                              child: isDownloading
                                                  ? SizedBox(
                                                      width: 22,
                                                      height: 22,
                                                      child:
                                                          CircularProgressIndicator(
                                                        value: filter
                                                                    .downloadProgress >
                                                                0.05
                                                            ? filter
                                                                .downloadProgress
                                                            : null,
                                                        strokeWidth: 2.4,
                                                        color: Colors.white,
                                                      ),
                                                    )
                                                  : Icon(
                                                      Icons
                                                          .auto_awesome_rounded,
                                                      color: Colors.white
                                                          .withValues(
                                                        alpha: 0.9,
                                                      ),
                                                      size: 20,
                                                    ),
                                            ),
                                          ),
                                          if (needsDownload)
                                            Positioned(
                                              bottom: -2,
                                              left: -2,
                                              child: Container(
                                                width: 21,
                                                height: 21,
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xEE141418),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: 1.3,
                                                  ),
                                                ),
                                                child: const Icon(
                                                  Icons.cloud_download_rounded,
                                                  color: Colors.white,
                                                  size: 12,
                                                ),
                                              ),
                                            )
                                          else if (isCachedCloud)
                                            Positioned(
                                              bottom: -2,
                                              left: -2,
                                              child: Container(
                                                width: 20,
                                                height: 20,
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFF16A34A),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: 1.3,
                                                  ),
                                                ),
                                                child: const Icon(
                                                  Icons.check_rounded,
                                                  color: Colors.white,
                                                  size: 12,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 7),
                                      Text(
                                        filter.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: isActive
                                              ? AppTheme.snapYellow
                                              : Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        filter.category,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white54,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
