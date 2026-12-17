import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';

/// Snapchat-inspired central capture button:
/// - Single tap: captures a photo.
/// - Long press: starts video recording with an animated circular progress ring.
/// - Drag up/down while holding: smoothly zooms camera in/out (`0.0` .. `1.0`).
class CaptureButton extends StatefulWidget {
  const CaptureButton({
    super.key,
    required this.isRecording,
    required this.recordingProgress,
    required this.isBusy,
    required this.onPhotoTap,
    required this.onVideoStart,
    required this.onVideoStop,
    this.onZoomDragUpdate,
  });

  final bool isRecording;

  /// Value from 0.0 to 1.0 representing elapsed video recording progress.
  final double recordingProgress;

  /// True while a photo is being processed.
  final bool isBusy;

  final VoidCallback onPhotoTap;
  final VoidCallback onVideoStart;
  final VoidCallback onVideoStop;

  /// Emits normalized linear zoom (`0.0` .. `1.0`) while dragging vertically
  /// during a long-press video recording.
  final ValueChanged<double>? onZoomDragUpdate;

  @override
  State<CaptureButton> createState() => _CaptureButtonState();
}

class _CaptureButtonState extends State<CaptureButton> {
  static const double _maxDragDistancePx = 260.0;

  bool _isPressed = false;
  bool _longPressActive = false;
  double _longPressStartGlobalY = 0.0;

  void _handleTap() {
    if (widget.isBusy || widget.isRecording) return;
    widget.onPhotoTap();
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    if (widget.isBusy) return;
    _longPressActive = true;
    _longPressStartGlobalY = details.globalPosition.dy;
    setState(() => _isPressed = true);
    widget.onVideoStart();
  }

  void _handleLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (!_longPressActive) return;
    // Dragging UP produces positive delta -> Zoom In (0.0 .. 1.0).
    // Dragging DOWN reduces zoom smoothly back toward 0.0.
    final upwardDelta = _longPressStartGlobalY - details.globalPosition.dy;
    final linearZoom = (upwardDelta / _maxDragDistancePx).clamp(0.0, 1.0);
    widget.onZoomDragUpdate?.call(linearZoom);
  }

  void _handleLongPressEnd(LongPressEndDetails _) {
    if (!_longPressActive) return;
    _longPressActive = false;
    setState(() => _isPressed = false);
    widget.onVideoStop();
  }

  void _handleLongPressCancel() {
    if (!_longPressActive) return;
    _longPressActive = false;
    setState(() => _isPressed = false);
    widget.onVideoStop();
  }

  @override
  Widget build(BuildContext context) {
    final isActiveRecording = widget.isRecording || _longPressActive;
    final outerSize = isActiveRecording ? 96.0 : (_isPressed ? 78.0 : 84.0);

    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: _handleTap,
      onLongPressStart: _handleLongPressStart,
      onLongPressMoveUpdate: _handleLongPressMoveUpdate,
      onLongPressEnd: _handleLongPressEnd,
      onLongPressCancel: _handleLongPressCancel,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: outerSize,
        height: outerSize,
        child: CustomPaint(
          painter: _CaptureRingPainter(
            isRecording: isActiveRecording,
            progress: widget.recordingProgress,
          ),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: isActiveRecording ? 38 : (_isPressed ? 60 : 66),
              height: isActiveRecording ? 38 : (_isPressed ? 60 : 66),
              decoration: BoxDecoration(
                color: isActiveRecording
                    ? AppTheme.recordRed
                    : Colors.white.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(
                  isActiveRecording ? 12 : 40,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: widget.isBusy && !isActiveRecording
                  ? const Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.black87,
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptureRingPainter extends CustomPainter {
  const _CaptureRingPainter({
    required this.isRecording,
    required this.progress,
  });

  final bool isRecording;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final strokeWidth = isRecording ? 5.5 : 4.5;
    final radius = (size.width / 2) - strokeWidth;

    final basePaint = Paint()
      ..color = isRecording
          ? Colors.white.withValues(alpha: 0.35)
          : Colors.white.withValues(alpha: 0.95)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawCircle(center, radius, basePaint);

    if (isRecording && progress > 0) {
      final progressPaint = Paint()
        ..shader = const SweepGradient(
          startAngle: -math.pi / 2,
          endAngle: 3 * math.pi / 2,
          colors: [AppTheme.recordRed, AppTheme.snapYellow, AppTheme.recordRed],
        ).createShader(Rect.fromCircle(center: center, radius: radius))
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CaptureRingPainter oldDelegate) {
    return oldDelegate.isRecording != isRecording ||
        oldDelegate.progress != progress;
  }
}
