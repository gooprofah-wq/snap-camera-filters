import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_constants.dart';
import 'core/app_theme.dart';
import 'screens/camera_screen.dart';
import 'services/ar_sticker_service.dart';
import 'services/device_control_service.dart';
import 'services/filter_service.dart';
import 'services/media_storage_service.dart';
import 'services/memories_service.dart';
import 'services/music_service.dart';
import 'services/permission_service.dart';
import 'services/snap_camera_kit_engine.dart';
import 'services/sound_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait for a crisp, fast Snapchat-style camera feel.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  // Edge-to-edge translucent system bars over the full-screen camera preview.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final filterService = FilterService();
  final arStickerService = ArStickerService();
  final soundService = SoundService();
  final memoriesService = MemoriesService();
  final musicService = MusicService();
  await Future.wait([
    filterService.initialize(),
    arStickerService.initialize(),
    soundService.initialize(),
    memoriesService.loadMemories(),
  ]);

  final snapCameraKitEngine = SnapCameraKitEngine();

  runApp(
    SnapNadeenApp(
      filterService: filterService,
      arStickerService: arStickerService,
      snapCameraKitEngine: snapCameraKitEngine,
      soundService: soundService,
      memoriesService: memoriesService,
      musicService: musicService,
      deviceControlService: const DeviceControlService(),
      permissionService: const PermissionService(),
      mediaStorageService: const MediaStorageService(),
    ),
  );
}

class SnapNadeenApp extends StatelessWidget {
  const SnapNadeenApp({
    super.key,
    required this.filterService,
    required this.arStickerService,
    required this.snapCameraKitEngine,
    required this.soundService,
    required this.memoriesService,
    required this.musicService,
    required this.deviceControlService,
    required this.permissionService,
    required this.mediaStorageService,
  });

  final FilterService filterService;
  final ArStickerService arStickerService;
  final SnapCameraKitEngine snapCameraKitEngine;
  final SoundService soundService;
  final MemoriesService memoriesService;
  final MusicService musicService;
  final DeviceControlService deviceControlService;
  final PermissionService permissionService;
  final MediaStorageService mediaStorageService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: CameraScreen(
        filterEngine: filterService,
        arStickerService: arStickerService,
        snapCameraKitEngine: snapCameraKitEngine,
        soundService: soundService,
        memoriesService: memoriesService,
        musicService: musicService,
        deviceControlService: deviceControlService,
        permissionService: permissionService,
        mediaStorageService: mediaStorageService,
      ),
    );
  }
}
