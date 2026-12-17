import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/editor_overlays.dart';

/// Result returned when the user chooses a sticker or photo-in-photo overlay.
class StickerSelectionResult {
  const StickerSelectionResult({
    required this.kind,
    required this.content,
    this.isCircularPhoto = false,
  });

  final StickerKind kind;
  final String content;
  final bool isCircularPhoto;
}

/// Snapchat-style translucent bottom sheet for adding emojis, dynamic
/// time/date badges, and Photo-in-Photo gallery overlays.
class StickerPickerSheet extends StatelessWidget {
  const StickerPickerSheet({super.key});

  static const List<String> _emojis = [
    '😍', '🔥', '✨', '💜', '😂', '🥰', '🤩', '😎',
    '👑', '🦋', '🌸', '🌙', '⭐', '💫', '🎉', '🎈',
    '❤️', '🤍', '🫶', '👏', '🙌', '💯', '📸', '🎬',
    '☕', '🌹', '🌴', '🌊', '⚡', '🎶', '🧸', '💎',
  ];

  static const List<String> _arabicMonths = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
  ];

  String _formatCurrentTime() {
    final now = DateTime.now();
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final minute = now.minute.toString().padLeft(2, '0');
    final period = now.hour >= 12 ? 'م' : 'ص';
    return '$hour12:$minute $period';
  }

  String _formatCurrentDate() {
    final now = DateTime.now();
    final month = _arabicMonths[now.month - 1];
    return '${now.day} $month ${now.year}';
  }

  Future<void> _pickPhotoOverlay(
    BuildContext context, {
    required bool isCircular,
  }) async {
    HapticFeedback.selectionClick();
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1080,
      imageQuality: 92,
    );
    if (picked == null || !context.mounted) return;
    Navigator.of(context).pop(
      StickerSelectionResult(
        kind: StickerKind.photoOverlay,
        content: picked.path,
        isCircularPhoto: isCircular,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final timeStr = _formatCurrentTime();
    final dateStr = _formatCurrentDate();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        decoration: const BoxDecoration(
          color: Color(0xF5141418),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: AppTheme.glassBorder)),
        ),
        child: SafeArea(
          top: false,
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
                const SizedBox(height: 16),
                const Text(
                  'الملصقات والصور المدمجة',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),

                // Photo-in-Photo buttons (Circle or Square)
                Row(
                  children: [
                    Expanded(
                      child: _ActionPillCard(
                        icon: Icons.add_photo_alternate_rounded,
                        title: 'صورة مربعة',
                        subtitle: 'من المعرض',
                        accent: AppTheme.snapYellow,
                        onTap: () =>
                            _pickPhotoOverlay(context, isCircular: false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ActionPillCard(
                        icon: Icons.account_circle_outlined,
                        title: 'صورة دائرية',
                        subtitle: 'من المعرض',
                        accent: const Color(0xFFB366FF),
                        onTap: () =>
                            _pickPhotoOverlay(context, isCircular: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Dynamic Time & Date Snapchat Badges
                const Text(
                  'الوقت والتاريخ',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(context).pop(
                            StickerSelectionResult(
                              kind: StickerKind.timeBadge,
                              content: timeStr,
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF5C169B), Color(0xFF8B3DFF)],
                            ),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                color: AppTheme.snapYellow,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                timeStr,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(context).pop(
                            StickerSelectionResult(
                              kind: StickerKind.dateBadge,
                              content: dateStr,
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.calendar_today_rounded,
                                color: AppTheme.snapYellow,
                                size: 17,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  dateStr,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Emoji & Reactions Grid
                const Text(
                  'الإيموجي والتفاعلات',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 8,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: _emojis.length,
                  itemBuilder: (_, idx) {
                    final emoji = _emojis[idx];
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).pop(
                          StickerSelectionResult(
                            kind: StickerKind.emoji,
                            content: emoji,
                          ),
                        );
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Center(
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 24),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionPillCard extends StatelessWidget {
  const _ActionPillCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: accent, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
