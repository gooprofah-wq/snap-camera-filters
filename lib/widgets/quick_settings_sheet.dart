import 'package:material_ui/material_ui.dart';

import '../core/app_constants.dart';
import '../core/app_theme.dart';
import '../services/filter_engine.dart';

/// Quick translucent settings sheet to manage cloud filters, offline cache,
/// and custom GitHub Raw JSON catalog URL.
class QuickSettingsSheet extends StatefulWidget {
  const QuickSettingsSheet({
    super.key,
    required this.filterEngine,
  });

  final FilterEngine filterEngine;

  @override
  State<QuickSettingsSheet> createState() => _QuickSettingsSheetState();
}

class _QuickSettingsSheetState extends State<QuickSettingsSheet> {
  late final TextEditingController _urlController;
  int _cacheBytes = 0;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.filterEngine.catalogUrl);
    _loadCacheSize();
  }

  Future<void> _loadCacheSize() async {
    final bytes = await widget.filterEngine.getCacheSizeBytes();
    if (mounted) {
      setState(() => _cacheBytes = bytes);
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return AnimatedBuilder(
      animation: widget.filterEngine,
      builder: (context, _) {
        final engine = widget.filterEngine;
        final totalCloud = engine.filters.where((f) => f.isCloud).length;
        final cachedCloud = engine.downloadedCloudCount;
        final cacheKb = (_cacheBytes / 1024).toStringAsFixed(1);

        return Container(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + bottomInset),
          decoration: const BoxDecoration(
            color: Color(0xF2141418),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(color: AppTheme.glassBorder),
            ),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      color: AppTheme.snapYellow,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'إدارة الفلاتر السحابية',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: engine.isUsingMockCatalog
                            ? Colors.amber.withValues(alpha: 0.16)
                            : Colors.greenAccent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        engine.isUsingMockCatalog
                            ? 'تجريبي'
                            : engine.catalogUrl.startsWith('http://')
                                ? 'سيرفر محلي'
                                : 'GitHub مباشر',
                        style: TextStyle(
                          color: engine.isUsingMockCatalog
                              ? Colors.amberAccent
                              : Colors.greenAccent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Stats row
                Row(
                  children: [
                    Expanded(
                      child: _StatCard(
                        label: 'مدمجة (Offline)',
                        value: '6 فلاتر',
                        icon: Icons.offline_bolt_rounded,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatCard(
                        label: 'سحابية محفوظة',
                        value: '$cachedCloud / $totalCloud',
                        icon: Icons.cloud_done_rounded,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatCard(
                        label: 'مساحة الكاش',
                        value: '$cacheKb KB',
                        icon: Icons.storage_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Quick source switcher chips (Wi-Fi Local / Emulator / GitHub)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _QuickPresetChip(
                      label: 'واي فاي محلي',
                      selected:
                          engine.catalogUrl == AppConstants.localWifiCatalogUrl,
                      onTap: () {
                        _urlController.text = AppConstants.localWifiCatalogUrl;
                        engine.updateCatalogUrl(
                          AppConstants.localWifiCatalogUrl,
                        );
                      },
                    ),
                    _QuickPresetChip(
                      label: 'محاكي (10.0.2.2)',
                      selected: engine.catalogUrl ==
                          AppConstants.localEmulatorCatalogUrl,
                      onTap: () {
                        _urlController.text =
                            AppConstants.localEmulatorCatalogUrl;
                        engine.updateCatalogUrl(
                          AppConstants.localEmulatorCatalogUrl,
                        );
                      },
                    ),
                    _QuickPresetChip(
                      label: 'GitHub المباشر',
                      selected: engine.catalogUrl ==
                          AppConstants.githubCloudCatalogUrl,
                      onTap: () {
                        _urlController.text =
                            AppConstants.githubCloudCatalogUrl;
                        engine.updateCatalogUrl(
                          AppConstants.githubCloudCatalogUrl,
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Custom Cloud Catalog URL field
                const Text(
                  'رابط كتالوج الفلاتر (السيرفر المحلي أو GitHub)',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _urlController,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'https://raw.githubusercontent.com/.../cloud_filters.json',
                    hintStyle: const TextStyle(color: Colors.white30, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.07),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppTheme.snapYellow),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Primary sync button
                FilledButton.icon(
                  onPressed: engine.isRefreshingCloud
                      ? null
                      : () async {
                          await engine.updateCatalogUrl(_urlController.text);
                          await _loadCacheSize();
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.snapYellow,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: engine.isRefreshingCloud
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : const Icon(Icons.cloud_sync_rounded),
                  label: const Text(
                    'حفظ الرابط وتحديث الفلاتر',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 10),

                // Clear cache button
                OutlinedButton.icon(
                  onPressed: cachedCloud == 0
                      ? null
                      : () async {
                          await engine.clearCloudCache();
                          await _loadCacheSize();
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  label: const Text('مسح ذاكرة الفلاتر السحابية المحمّلة'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Icon(icon, color: AppTheme.snapYellow, size: 20),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickPresetChip extends StatelessWidget {
  const _QuickPresetChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.black : Colors.white70,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      selected: selected,
      selectedColor: AppTheme.snapYellow,
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      side: BorderSide(
        color: selected ? AppTheme.snapYellow : Colors.white24,
      ),
      onSelected: (_) => onTap(),
    );
  }
}
