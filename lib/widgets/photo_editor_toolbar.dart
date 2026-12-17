import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';

/// Snapchat-style floating vertical creative toolbar on the right edge of the
/// photo preview/editor screen.
class PhotoEditorToolbar extends StatelessWidget {
  const PhotoEditorToolbar({
    super.key,
    required this.isDrawingMode,
    required this.isEraserMode,
    required this.hasStrokes,
    required this.hasActiveFilter,
    required this.hasAttachedMusic,
    required this.onAddText,
    required this.onToggleDrawing,
    required this.onToggleEraser,
    required this.onUndoStroke,
    required this.onOpenStickers,
    required this.onOpenCropRotate,
    required this.onCycleFilter,
    required this.onOpenMusic,
  });

  final bool isDrawingMode;
  final bool isEraserMode;
  final bool hasStrokes;
  final bool hasActiveFilter;
  final bool hasAttachedMusic;
  final VoidCallback onAddText;
  final VoidCallback onToggleDrawing;
  final VoidCallback onToggleEraser;
  final VoidCallback onUndoStroke;
  final VoidCallback onOpenStickers;
  final VoidCallback onOpenCropRotate;
  final VoidCallback onCycleFilter;
  final VoidCallback onOpenMusic;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: AppTheme.glassDark,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppTheme.glassBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Text Tool (T)
              _ToolIconButton(
                icon: Icons.title_rounded,
                tooltip: 'إضافة نص',
                onTap: onAddText,
              ),
              const SizedBox(height: 8),

              // 2. Doodle Pen
              _ToolIconButton(
                icon: Icons.brush_rounded,
                tooltip: isDrawingMode ? 'إنهاء الرسم' : 'قلم الرسم الحر',
                isActive: isDrawingMode && !isEraserMode,
                onTap: onToggleDrawing,
              ),

              // Extra drawing controls right inside the rail when drawing
              if (isDrawingMode) ...[
                const SizedBox(height: 8),
                _ToolIconButton(
                  icon: Icons.auto_fix_normal_rounded,
                  tooltip: isEraserMode ? 'العودة للقلم' : 'ممحاة',
                  isActive: isEraserMode,
                  onTap: onToggleEraser,
                ),
                if (hasStrokes) ...[
                  const SizedBox(height: 8),
                  _ToolIconButton(
                    icon: Icons.undo_rounded,
                    tooltip: 'تراجع عن آخر خط',
                    onTap: onUndoStroke,
                  ),
                ],
              ],

              const SizedBox(height: 8),

              // 3. Stickers & Photo-in-Photo
              _ToolIconButton(
                icon: Icons.emoji_emotions_outlined,
                tooltip: 'ملصقات وصورة فوق الصورة',
                onTap: onOpenStickers,
              ),
              const SizedBox(height: 8),

              // 4. Crop & Rotate
              _ToolIconButton(
                icon: Icons.crop_rotate_rounded,
                tooltip: 'قص وتدوير الصورة',
                onTap: onOpenCropRotate,
              ),
              const SizedBox(height: 8),

              // 5. Post-capture Filters
              _ToolIconButton(
                icon: Icons.auto_awesome_rounded,
                tooltip: 'تبديل الفلتر (أو اسحب يميناً/يساراً)',
                isActive: hasActiveFilter,
                onTap: onCycleFilter,
              ),
              const SizedBox(height: 8),

              // 6. Add Music / Audio Track
              _ToolIconButton(
                icon: Icons.music_note_rounded,
                tooltip: 'إضافة صوت أو موسيقى',
                isActive: hasAttachedMusic,
                onTap: onOpenMusic,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolIconButton extends StatelessWidget {
  const _ToolIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isActive = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isActive ? AppTheme.snapYellow : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              icon,
              size: 22,
              color: isActive ? Colors.black : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
