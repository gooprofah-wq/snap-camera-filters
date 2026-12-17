import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/music_track.dart';

/// Bottom sheet to trim the music start second and balance music vs. original
/// video audio volume with live real-time preview updates.
class AudioMixSheet extends StatefulWidget {
  const AudioMixSheet({
    super.key,
    required this.config,
    required this.isVideo,
    required this.onChanged,
    required this.onChangeTrack,
    required this.onRemoveTrack,
  });

  final AttachedAudioConfig config;
  final bool isVideo;
  final ValueChanged<AttachedAudioConfig> onChanged;
  final VoidCallback onChangeTrack;
  final VoidCallback onRemoveTrack;

  @override
  State<AudioMixSheet> createState() => _AudioMixSheetState();
}

class _AudioMixSheetState extends State<AudioMixSheet> {
  late AttachedAudioConfig _current;

  @override
  void initState() {
    super.initState();
    _current = widget.config;
  }

  void _update(AttachedAudioConfig next) {
    setState(() => _current = next);
    widget.onChanged(next);
  }

  String _formatSec(double seconds) {
    final s = seconds.round();
    final mins = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$mins:$rem';
  }

  @override
  Widget build(BuildContext context) {
    final maxStart = (_current.track.durationSeconds - 2).clamp(0, 120).toDouble();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        decoration: const BoxDecoration(
          color: Color(0xF5141418),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: AppTheme.glassBorder)),
        ),
        child: SafeArea(
          top: false,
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

              // Active Track Header
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF5C169B), Color(0xFF8B3DFF)],
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.music_note_rounded,
                      color: AppTheme.snapYellow,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _current.track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _current.track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onChangeTrack();
                    },
                    child: const Text(
                      'تغيير',
                      style: TextStyle(
                        color: AppTheme.snapYellow,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Start Second Trimmer
              if (maxStart > 0) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'ثانية بداية المقطع',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _formatSec(_current.startSeconds),
                      style: const TextStyle(
                        color: AppTheme.snapYellow,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _current.startSeconds.clamp(0.0, maxStart),
                  min: 0.0,
                  max: maxStart,
                  divisions: maxStart.round().clamp(1, 120),
                  activeColor: AppTheme.snapYellow,
                  onChanged: (v) => _update(_current.copyWith(startSeconds: v)),
                ),
                const SizedBox(height: 8),
              ],

              // Music Volume Slider
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'مستوى صوت الموسيقى',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${(_current.musicVolume * 100).round()}%',
                    style: const TextStyle(
                      color: AppTheme.snapYellow,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _current.musicVolume,
                min: 0.0,
                max: 1.0,
                activeColor: AppTheme.snapYellow,
                onChanged: (v) => _update(_current.copyWith(musicVolume: v)),
              ),

              // Original Video Volume Slider (videos only)
              if (widget.isVideo) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'مستوى صوت الفيديو الأصلي',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${(_current.originalVideoVolume * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _current.originalVideoVolume,
                  min: 0.0,
                  max: 1.0,
                  activeColor: Colors.white,
                  onChanged: (v) =>
                      _update(_current.copyWith(originalVideoVolume: v)),
                ),
              ],

              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onRemoveTrack();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.recordRed,
                        side: const BorderSide(color: AppTheme.recordRed),
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      label: const Text('إزالة الصوت'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.snapYellow,
                        foregroundColor: Colors.black,
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        'تم',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
