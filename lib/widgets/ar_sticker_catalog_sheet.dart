import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/ar_sticker_filter.dart';
import '../services/ar_sticker_service.dart';

/// Bottom sheet displaying the 15 Cloud Animal & Accessory AR Stickers (`ar_filters.json`)
/// with category filtering, cloud download badges, and offline checkmarks (✓).
class ArStickerCatalogSheet extends StatefulWidget {
  const ArStickerCatalogSheet({
    super.key,
    required this.arStickerService,
    required this.onSelectSticker,
    required this.onClearSticker,
  });

  final ArStickerService arStickerService;
  final ValueChanged<ArStickerFilter> onSelectSticker;
  final VoidCallback onClearSticker;

  @override
  State<ArStickerCatalogSheet> createState() => _ArStickerCatalogSheetState();
}

class _ArStickerCatalogSheetState extends State<ArStickerCatalogSheet> {
  static const List<String> _categories = [
    'الكل',
    'حيوانات',
    'تيجان',
    'نظارات',
    'مؤثرات',
  ];

  String _selectedCategory = 'الكل';

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AnimatedBuilder(
        animation: widget.arStickerService,
        builder: (context, _) {
          final all = widget.arStickerService.stickers;
          final activeId = widget.arStickerService.activeSticker?.id;
          final filtered = _selectedCategory == 'الكل'
              ? all
              : all.where((s) => s.category == _selectedCategory).toList();

          return Container(
            height: MediaQuery.of(context).size.height * 0.68,
            decoration: const BoxDecoration(
              color: Color(0xFF121218),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(top: BorderSide(color: Colors.white12)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Row(
                    children: [
                      const Text(
                        '🦊 فلاتر الحيوانات والإكسسوارات',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      if (activeId != null)
                        TextButton.icon(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.onClearSticker();
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(
                            Icons.block_rounded,
                            size: 16,
                            color: Colors.redAccent,
                          ),
                          label: const Text(
                            'إزالة',
                            style: TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      IconButton(
                        onPressed: widget.arStickerService.isRefreshing
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                widget.arStickerService.refreshCatalog();
                              },
                        tooltip: 'تحديث من السحابة',
                        icon: widget.arStickerService.isRefreshing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppTheme.snapYellow,
                                ),
                              )
                            : const Icon(
                                Icons.cloud_sync_rounded,
                                color: Colors.white70,
                              ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'محمّل على جهازك: ${widget.arStickerService.downloadedCount} / ${all.length}  •  اختر أي فلتر لتنزيله والعمل به بدون إنترنت',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final cat = _categories[index];
                      final isSelected = _selectedCategory == cat;
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedCategory = cat);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppTheme.snapYellow
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Center(
                            child: Text(
                              cat,
                              style: TextStyle(
                                color: isSelected ? Colors.black : Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cloud_off_rounded,
                                color: Colors.white38,
                                size: 42,
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'جاري تحميل قائمة فلاتر الحيوانات من GitHub...',
                                style: TextStyle(color: Colors.white60),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: () =>
                                    widget.arStickerService.refreshCatalog(),
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('تحديث الآن'),
                              ),
                            ],
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.86,
                          ),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final isActive = item.id == activeId;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                widget.onSelectSticker(item);
                                Navigator.of(context).pop();
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      item.gradientColors.first
                                          .withValues(alpha: 0.32),
                                      item.gradientColors.last
                                          .withValues(alpha: 0.22),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: isActive
                                        ? AppTheme.snapYellow
                                        : Colors.white12,
                                    width: isActive ? 2.2 : 1,
                                  ),
                                ),
                                child: Stack(
                                  children: [
                                    Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 54,
                                            height: 54,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              gradient: LinearGradient(
                                                colors: item.gradientColors,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: item
                                                      .gradientColors.first
                                                      .withValues(alpha: 0.35),
                                                  blurRadius: 10,
                                                ),
                                              ],
                                            ),
                                            child: Center(
                                              child: Text(
                                                item.emoji,
                                                style: const TextStyle(
                                                  fontSize: 28,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            child: Text(
                                              item.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            item.category,
                                            style: const TextStyle(
                                              color: Colors.white54,
                                              fontSize: 10,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // Status badge: Downloading / Downloaded (✓) / Cloud Download
                                    Positioned(
                                      top: 8,
                                      left: 8,
                                      child: Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          color: item.isDownloaded
                                              ? const Color(0xFF16A34A)
                                              : Colors.black
                                                  .withValues(alpha: 0.55),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white24,
                                            width: 1,
                                          ),
                                        ),
                                        child: Center(
                                          child: item.isDownloading
                                              ? const SizedBox(
                                                  width: 12,
                                                  height: 12,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: AppTheme.snapYellow,
                                                  ),
                                                )
                                              : Icon(
                                                  item.isDownloaded
                                                      ? Icons.check_rounded
                                                      : Icons
                                                          .cloud_download_outlined,
                                                  color: Colors.white,
                                                  size: 14,
                                                ),
                                        ),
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
          );
        },
      ),
    );
  }
}
