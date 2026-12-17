import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/music_track.dart';
import '../services/music_service.dart';

/// 3-tab Snapchat-style Music Picker bottom sheet:
/// 1. GitHub Cloud Library (15 categorized MP3 tracks with offline caching)
/// 2. Live Deezer Public Search API (millions of 30s MP3 previews, no API key)
/// 3. Local Device Audio Picker (`file_picker`)
class MusicPickerSheet extends StatefulWidget {
  const MusicPickerSheet({
    super.key,
    required this.musicService,
  });

  final MusicService musicService;

  @override
  State<MusicPickerSheet> createState() => _MusicPickerSheetState();
}

class _MusicPickerSheetState extends State<MusicPickerSheet>
    with SingleTickerProviderStateMixin {
  static const List<String> _categories = [
    'الكل',
    'ترند عربي',
    'ترند عالمي',
    'شرقي',
    'حماسي',
    'هادئ',
    'سينمائي',
    'ترند',
  ];

  static const List<String> _quickQueries = [
    'عربي',
    'عمرو دياب',
    'نانسي عجرم',
    'Lo-Fi',
    'Pop Hits',
    'Cinematic',
  ];

  late final TabController _tabController;
  late final AudioPlayer _previewPlayer;
  final TextEditingController _searchController = TextEditingController();

  String _selectedCategory = 'الكل';
  String? _playingTrackId;
  String? _downloadingTrackId;

  List<MusicTrack> _deezerResults = const [];
  bool _isSearchingDeezer = false;
  String? _deezerError;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _previewPlayer = AudioPlayer();
    _previewPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingTrackId = null);
    });
    widget.musicService.loadCloudTracks();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _tabController.dispose();
    _previewPlayer.dispose();
    super.dispose();
  }

  Future<void> _togglePreviewPlay(MusicTrack track) async {
    HapticFeedback.selectionClick();
    if (_playingTrackId == track.id) {
      await _previewPlayer.stop();
      if (mounted) setState(() => _playingTrackId = null);
      return;
    }

    try {
      await _previewPlayer.stop();
      if (track.isLocalFile) {
        await _previewPlayer.play(DeviceFileSource(track.localPath!));
      } else {
        final freshUrl =
            await widget.musicService.resolvePlayableRemoteUrl(track);
        if (freshUrl == null || freshUrl.isEmpty) return;
        await _previewPlayer.play(UrlSource(freshUrl));
      }
      if (mounted) setState(() => _playingTrackId = track.id);
    } catch (_) {
      if (mounted) {
        setState(() => _playingTrackId = null);
      }
    }
  }

  Future<void> _selectTrack(MusicTrack track) async {
    if (_downloadingTrackId != null) return;
    HapticFeedback.lightImpact();
    await _previewPlayer.stop();
    setState(() {
      _playingTrackId = null;
      _downloadingTrackId = track.id;
    });

    try {
      final localPath = await widget.musicService.ensureLocalAudioFile(track);
      int durationSec = track.durationSeconds;

      // Probe true file duration cleanly for device-picked files.
      if (track.source == MusicSource.deviceFile) {
        try {
          await _previewPlayer.setSource(DeviceFileSource(localPath));
          final d = await _previewPlayer.getDuration();
          if (d != null && d.inSeconds >= 2) {
            durationSec = d.inSeconds;
          }
        } catch (_) {}
      }

      if (!mounted) return;
      Navigator.of(context).pop(
        AttachedAudioConfig(
          track: track.copyWith(
            localPath: localPath,
            durationSeconds: durationSec,
          ),
          localFilePath: localPath,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _downloadingTrackId = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر تجهيز المقطع الصوتي — تحقق من الاتصال بالإنترنت',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() {
        _deezerResults = const [];
        _deezerError = null;
        _isSearchingDeezer = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 450), () {
      _runDeezerSearch(value);
    });
  }

  Future<void> _runDeezerSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;

    setState(() {
      _isSearchingDeezer = true;
      _deezerError = null;
    });

    try {
      final results = await widget.musicService.searchDeezer(q);
      if (!mounted) return;
      setState(() {
        _deezerResults = results;
        _isSearchingDeezer = false;
        if (results.isEmpty) {
          _deezerError = 'لم يتم العثور على نتائج لـ "$q"';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSearchingDeezer = false;
        _deezerError = 'تعذر الاتصال بخدمة البحث — تحقق من الإنترنت';
      });
    }
  }

  Future<void> _pickDeviceAudio() async {
    HapticFeedback.selectionClick();
    try {
      final track = await widget.musicService.pickAudioFromDevice();
      if (track == null || !mounted) return;
      await _selectTrack(track);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر فتح مدير الصوتيات في الهاتف',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.78;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        height: height,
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
              const Text(
                'إضافة صوت أو موسيقى',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              TabBar(
                controller: _tabController,
                indicatorColor: AppTheme.snapYellow,
                labelColor: AppTheme.snapYellow,
                unselectedLabelColor: Colors.white60,
                labelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                tabs: const [
                  Tab(icon: Icon(Icons.library_music_rounded, size: 19), text: 'مكتبة سناب'),
                  Tab(icon: Icon(Icons.search_rounded, size: 19), text: 'بحث مباشر'),
                  Tab(icon: Icon(Icons.folder_open_rounded, size: 19), text: 'من الهاتف'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildCloudLibraryTab(),
                    _buildDeezerSearchTab(),
                    _buildDevicePickerTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCloudLibraryTab() {
    return AnimatedBuilder(
      animation: widget.musicService,
      builder: (context, _) {
        final service = widget.musicService;
        final allTracks = service.cloudTracks;
        final filtered = _selectedCategory == 'الكل'
            ? allTracks
            : allTracks
                .where((t) => t.category == _selectedCategory)
                .toList();

        return Column(
          children: [
            SizedBox(
              height: 48,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                    onSelected: (_) => setState(() => _selectedCategory = cat),
                  );
                },
              ),
            ),
            Expanded(
              child: service.isLoadingCloud && allTracks.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppTheme.snapYellow,
                      ),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                service.cloudError ?? 'لا توجد مقاطع في هذا التصنيف',
                                style: const TextStyle(color: Colors.white60),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.tonal(
                                onPressed: () => service.loadCloudTracks(
                                  forceRefresh: true,
                                ),
                                child: const Text('إعادة المحاولة'),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) =>
                              _buildTrackTile(filtered[idx]),
                        ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDeezerSearchTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchController,
            onChanged: _onSearchChanged,
            onSubmitted: _runDeezerSearch,
            textInputAction: TextInputAction.search,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'ابحث عن أي أغنية أو فنان عبر Deezer...',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 13.5),
              prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.snapYellow),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white54),
                      onPressed: () {
                        _searchController.clear();
                        _onSearchChanged('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.08),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _quickQueries.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final q = _quickQueries[idx];
              return ActionChip(
                label: Text(
                  q,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                backgroundColor: Colors.white.withValues(alpha: 0.07),
                onPressed: () {
                  _searchController.text = q;
                  _runDeezerSearch(q);
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _isSearchingDeezer
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.snapYellow),
                )
              : _deezerResults.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Text(
                          _deezerError ??
                              'ابحث باللغة العربية أو الإنجليزية للوصول لملايين المقاطع الصوتية (30 ثانية بجودة عالية).',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                      itemCount: _deezerResults.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) =>
                          _buildTrackTile(_deezerResults[idx]),
                    ),
        ),
      ],
    );
  }

  Widget _buildDevicePickerTab() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                color: AppTheme.snapYellow.withValues(alpha: 0.14),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTheme.snapYellow.withValues(alpha: 0.5),
                ),
              ),
              child: const Icon(
                Icons.audio_file_rounded,
                color: AppTheme.snapYellow,
                size: 38,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'اختر ملفاً صوتياً من هاتفك',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'يدعم ملفات MP3 و M4A و WAV المحفوظة على جهازك مع إمكانية قص ثانية البداية ودمجها.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _downloadingTrackId != null ? null : _pickDeviceAudio,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.snapYellow,
                foregroundColor: Colors.black,
                minimumSize: const Size(220, 50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text(
                'استعراض ملفات الصوت',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrackTile(MusicTrack track) {
    final isPlaying = _playingTrackId == track.id;
    final isDownloading = _downloadingTrackId == track.id;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPlaying
              ? AppTheme.snapYellow.withValues(alpha: 0.7)
              : Colors.white10,
        ),
      ),
      child: Row(
        children: [
          // Play/Pause cover thumbnail
          GestureDetector(
            onTap: () => _togglePreviewPlay(track),
            child: Stack(
              alignment: Alignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: track.coverUrl != null
                      ? Image.network(
                          track.coverUrl!,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _defaultCover(),
                        )
                      : _defaultCover(),
                ),
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    color: AppTheme.snapYellow,
                    size: 26,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Title & Artist & Duration
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const Text(
                      ' • ',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                    Text(
                      '${track.durationSeconds}ث',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (track.isLocalFile)
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF22C55E),
                        size: 15,
                      )
                    else
                      const Icon(
                        Icons.cloud_download_outlined,
                        color: Colors.white54,
                        size: 15,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Download / Select Track Button
          FilledButton.icon(
            onPressed: _downloadingTrackId != null
                ? null
                : () => _selectTrack(track),
            style: FilledButton.styleFrom(
              backgroundColor: track.isLocalFile
                  ? const Color(0xFF22C55E)
                  : AppTheme.snapYellow,
              foregroundColor: track.isLocalFile ? Colors.white : Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            icon: isDownloading
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : Icon(
                    track.isLocalFile
                        ? Icons.check_rounded
                        : Icons.cloud_download_rounded,
                    size: 16,
                  ),
            label: Text(
              track.isLocalFile ? 'اختيار' : 'تحميل',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _defaultCover() {
    return Container(
      width: 48,
      height: 48,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF5C169B), Color(0xFF8B3DFF)],
        ),
      ),
      child: const Icon(Icons.music_note_rounded, color: Colors.white38),
    );
  }
}
