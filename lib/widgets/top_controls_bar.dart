import 'dart:ui';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';

/// Floating translucent top action bar for camera controls:
/// - Sound effects mute/unmute, cloud refresh, and quick settings
/// - Snap AR / Color Filters switcher pill (or live recording timer)
/// - Flash (supports Front Screen Flash in both modes) & Animated Camera Switch
class TopControlsBar extends StatelessWidget {
  const TopControlsBar({
    super.key,
    required this.flashMode,
    required this.isRecording,
    required this.recordingElapsed,
    required this.isRefreshingCloud,
    required this.isSnapArMode,
    required this.soundEnabled,
    required this.cameraFlipTurns,
    required this.onToggleEngineMode,
    required this.onToggleSound,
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
  final bool soundEnabled;
  final double cameraFlipTurns;
  final VoidCallback onToggleEngineMode;
  final VoidCallback onToggleSound;
  final VoidCallback onSwitchCamera;
  final VoidCallback onCycleFlash;
  final VoidCallback onRefreshCloud;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Settings, Cloud Sync & Sound Effects cluster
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
                    const SizedBox(width: 8),
                    _GlassIconButton(
                      icon: Icons.cloud_sync_rounded,
                      tooltip: 'تحديث الفلاتر',
                      isSpinning: isRefreshingCloud,
                      onTap: onRefreshCloud,
                    ),
                    const SizedBox(width: 8),
                    _GlassIconButton(
                      icon: soundEnabled
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      tooltip: soundEnabled
                          ? 'كتم المؤثرات الصوتية'
                          : 'تفعيل المؤثرات الصوتية',
                      iconColor: soundEnabled
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.45),
                      onTap: onToggleSound,
                    ),
                  ],
                ),
              ),
            ),

            // Recording timer badge OR Snap AR / Color mode switcher pill
            if (isRecording)
              _RecordingTimerPill(elapsed: recordingElapsed)
            else
              _EngineModePill(
                isSnapArMode: isSnapArMode,
                onTap: onToggleEngineMode,
              ),

            // Flash & Animated Camera Switch cluster
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isRecording) ...[
                  _GlassIconButton(
                    icon: _flashIcon(flashMode),
                    tooltip: _flashTooltip(flashMode),
                    iconColor: flashMode == FlashMode.none
                        ? Colors.white
                        : AppTheme.snapYellow,
                    onTap: onCycleFlash,
                  ),
                  const SizedBox(width: 8),
                ],
                _GlassIconButton(
                  icon: Icons.cameraswitch_rounded,
                  tooltip: 'تبديل الكاميرا',
                  rotationTurns: cameraFlipTurns,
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
      FlashMode.on => 'الفلاش مفعل (يدعم فلاش السيلفي)',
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isSnapArMode
                  ? AppTheme.snapYellow.withValues(alpha: 0.92)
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
                  size: 15,
                  color: isSnapArMode ? Colors.black : Colors.white,
                ),
                const SizedBox(width: 5),
                Text(
                  isSnapArMode ? 'عدسات سناب' : 'فلاتر الألوان',
                  style: TextStyle(
                    color: isSnapArMode ? Colors.black : Colors.white,
                    fontSize: 12,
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
    this.rotationTurns = 0.0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color iconColor;
  final bool isSpinning;
  final double rotationTurns;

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
                width: 42,
                height: 42,
                child: Center(
                  child: isSpinning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppTheme.snapYellow,
                          ),
                        )
                      : AnimatedRotation(
                          turns: rotationTurns,
                          duration: const Duration(milliseconds: 360),
                          curve: Curves.easeOutBack,
                          child: Icon(icon, color: iconColor, size: 21),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
