import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../core/app_theme.dart';
import '../models/captured_media.dart';
import '../services/media_storage_service.dart';

/// Instant full-screen preview displayed right after capturing a photo or video.
/// Offers one-tap Save to Gallery (`gal`), Quick Share (`share_plus`), and Close.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({
    super.key,
    required this.media,
    required this.storageService,
  });

  final CapturedMedia media;
  final MediaStorageService storageService;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  VideoPlayerController? _videoController;
  bool _isVideoReady = false;
  bool _isMuted = false;
  bool _isSaving = false;
  bool _isSaved = false;
  bool _isSharing = false;

  @override
  void initState() {
    super.initState();
    if (widget.media.isVideo) {
      _initVideo();
    }
  }

  Future<void> _initVideo() async {
    final controller = VideoPlayerController.file(File(widget.media.filePath));
    _videoController = controller;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
      if (mounted) {
        setState(() => _isVideoReady = true);
      }
    } catch (_) {
      if (mounted) {
        _showToast('تعذر تشغيل معاينة الفيديو');
      }
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    // Clean up temporary capture file when leaving preview.
    widget.storageService.deleteTempFile(widget.media.filePath);
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving || _isSaved) return;
    HapticFeedback.lightImpact();
    setState(() => _isSaving = true);

    try {
      await widget.storageService.saveToGallery(widget.media);
      if (mounted) {
        setState(() => _isSaved = true);
        _showToast(
          widget.media.isVideo
              ? 'تم حفظ الفيديو في الاستوديو بنجاح'
              : 'تم حفظ الصورة في الاستوديو بنجاح',
        );
      }
    } catch (_) {
      if (mounted) {
        _showToast('تعذر الحفظ — تأكد من منح صلاحية التخزين');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _handleShare() async {
    if (_isSharing) return;
    HapticFeedback.selectionClick();
    setState(() => _isSharing = true);
    try {
      await widget.storageService.shareMedia(widget.media);
    } catch (_) {
      if (mounted) {
        _showToast('تعذر فتح نافذة المشاركة');
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  void _togglePlayPause() {
    final controller = _videoController;
    if (controller == null || !_isVideoReady) return;
    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  void _toggleMute() {
    final controller = _videoController;
    if (controller == null || !_isVideoReady) return;
    setState(() {
      _isMuted = !_isMuted;
      controller.setVolume(_isMuted ? 0.0 : 1.0);
    });
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, textAlign: TextAlign.center),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-screen captured photo or video
          if (widget.media.isVideo)
            _buildVideoPreview()
          else
            InteractiveViewer(
              minScale: 1.0,
              maxScale: 3.0,
              child: Image.file(
                File(widget.media.filePath),
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
              ),
            ),

          // Top subtle gradient for button visibility
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 120,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.55),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom subtle gradient for action buttons
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 170,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.72),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Top bar: Close button & Mute toggle (for videos)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _PreviewGlassButton(
                      icon: Icons.close_rounded,
                      tooltip: 'إغلاق والعودة للكاميرا',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    if (widget.media.isVideo && _isVideoReady)
                      _PreviewGlassButton(
                        icon: _isMuted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        tooltip: _isMuted ? 'تشغيل الصوت' : 'كتم الصوت',
                        onTap: _toggleMute,
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Bottom action dock: Save to Gallery + Quick Share
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Row(
                  children: [
                    // Primary Save to Gallery button
                    Expanded(
                      flex: 3,
                      child: SizedBox(
                        height: 56,
                        child: FilledButton.icon(
                          onPressed: _isSaving ? null : _handleSave,
                          style: FilledButton.styleFrom(
                            backgroundColor: _isSaved
                                ? const Color(0xFF22C55E)
                                : AppTheme.snapYellow,
                            foregroundColor:
                                _isSaved ? Colors.white : Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                            elevation: 4,
                          ),
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: Colors.black,
                                  ),
                                )
                              : Icon(
                                  _isSaved
                                      ? Icons.check_circle_rounded
                                      : Icons.save_alt_rounded,
                                  size: 24,
                                ),
                          label: Text(
                            _isSaved ? 'تم الحفظ' : 'حفظ في الاستوديو',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Quick Share button
                    Expanded(
                      flex: 2,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                          child: SizedBox(
                            height: 56,
                            child: OutlinedButton.icon(
                              onPressed: _isSharing ? null : _handleShare,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: AppTheme.glassDark,
                                foregroundColor: Colors.white,
                                side: const BorderSide(
                                  color: AppTheme.glassBorder,
                                  width: 1.2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(28),
                                ),
                              ),
                              icon: _isSharing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.share_rounded, size: 22),
                              label: const Text(
                                'مشاركة',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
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
    );
  }

  Widget _buildVideoPreview() {
    final controller = _videoController;
    if (!_isVideoReady || controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.snapYellow),
      );
    }

    return GestureDetector(
      onTap: _togglePlayPause,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          ),
          if (!controller.value.isPlaying)
            Center(
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PreviewGlassButton extends StatelessWidget {
  const _PreviewGlassButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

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
              side: BorderSide(color: AppTheme.glassBorder),
            ),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 46,
                height: 46,
                child: Icon(icon, color: Colors.white, size: 24),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
