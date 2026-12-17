import 'dart:ui';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';

/// Floating translucent top action bar for camera controls.
class TopControlsBar extends StatelessWidget {
  const TopControlsBar({
    super.key,
    required this.flashMode,
    required this.isRecording,
    required this.recordingElapsed,
    required this.isRefreshingCloud,
    required this.isSnapArMode,
    required this.onToggleEngineMode,
    required this.onSwitchCamera,
    required this.onCycleFlash,
    required this.onRefreshCloud,
    required this.onOpenSettings,
  });

  final FlashMode flashMode;
  final bool isRecording;
  final Duration recordingElapsed;
  final bool isRefreshingCloud;
  final bool isSnapArMode;
  final VoidCallback onToggleEngineMode;
  final VoidCallback onSwitchCamera;
  final VoidCallback onCycleFlash;
  final VoidCallback onRefreshCloud;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Settings & Cloud Refresh cluster (start side in RTL)
            AnimatedOpacity(
              opacity: isRecording ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: isRecording,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _GlassIconButton(
                      icon: Icons.tune_rounded,
                      tooltip: 'الإعدادات السريعة',
                      onTap: onOpenSettings,
                    ),
                    const SizedBox(width: 10),
                    _GlassIconButton(
                      icon: Icons.cloud_sync_rounded,
                      tooltip: 'تحديث الفلاتر السحابية',
                      isSpinning: isRefreshingCloud,
                      onTap: onRefreshCloud,
                    ),
                  ],
                ),
              ),
            ),

            // Recording indicator badge OR Snap AR / Color mode pill in center
            if (isRecording)
              _RecordingTimerPill(elapsed: recordingElapsed)
            else
              _EngineModePill(
                isSnapArMode: isSnapArMode,
                onTap: onToggleEngineMode,
              ),

            // Flash & Camera Switch cluster (end side in RTL)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isRecording && !isSnapArMode) ...[
                  _GlassIconButton(
                    icon: _flashIcon(flashMode),
                    tooltip: _flashTooltip(flashMode),
                    iconColor: flashMode == FlashMode.none
                        ? Colors.white
                        : AppTheme.snapYellow,
                    onTap: onCycleFlash,
                  ),
                  const SizedBox(width: 10),
                ],
                _GlassIconButton(
                  icon: Icons.cameraswitch_rounded,
                  tooltip: 'تبديل الكاميرا',
                  onTap: onSwitchCamera,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _flashIcon(FlashMode mode) {
    return switch (mode) {
      FlashMode.none => Icons.flash_off_rounded,
      FlashMode.auto => Icons.flash_auto_rounded,
      FlashMode.on => Icons.flash_on_rounded,
      FlashMode.always => Icons.flashlight_on_rounded,
    };
  }

  String _flashTooltip(FlashMode mode) {
    return switch (mode) {
      FlashMode.none => 'الفلاش مغلق',
      FlashMode.auto => 'فلاش تلقائي',
      FlashMode.on => 'الفلاش مفعل',
      FlashMode.always => 'إضاءة مستمرة',
    };
  }
}

class _RecordingTimerPill extends StatelessWidget {
  const _RecordingTimerPill({required this.elapsed});

  final Duration elapsed;

  @override
  Widget build(BuildContext context) {
    final minutes = elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: AppTheme.recordRed.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$minutes:$seconds',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EngineModePill extends StatelessWidget {
  const _EngineModePill({
    required this.isSnapArMode,
    required this.onTap,
  });

  final bool isSnapArMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: isSnapArMode
                  ? AppTheme.snapYellow.withValues(alpha: 0.9)
                  : AppTheme.glassDark,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isSnapArMode ? AppTheme.snapYellow : AppTheme.glassBorder,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSnapArMode
                      ? Icons.face_retouching_natural_rounded
                      : Icons.palette_rounded,
                  size: 16,
                  color: isSnapArMode ? Colors.black : Colors.white,
                ),
                const SizedBox(width: 6),
                Text(
                  isSnapArMode ? 'عدسات سناب AR' : 'فلاتر الألوان',
                  style: TextStyle(
                    color: isSnapArMode ? Colors.black : Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor = Colors.white,
    this.isSpinning = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color iconColor;
  final bool isSpinning;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Material(
            color: AppTheme.glassDark,
            shape: const CircleBorder(
              side: BorderSide(color: AppTheme.glassBorder, width: 1),
            ),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 46,
                height: 46,
                child: Center(
                  child: isSpinning
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppTheme.snapYellow,
                          ),
                        )
                      : Icon(icon, color: iconColor, size: 23),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
