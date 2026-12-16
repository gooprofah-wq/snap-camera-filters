import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/app_constants.dart';
import 'core/app_theme.dart';
import 'screens/camera_screen.dart';
import 'services/filter_service.dart';
import 'services/media_storage_service.dart';
import 'services/permission_service.dart';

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
  await filterService.initialize();

  runApp(
    SnapNadeenApp(
      filterService: filterService,
      permissionService: const PermissionService(),
      mediaStorageService: const MediaStorageService(),
    ),
  );
}

class SnapNadeenApp extends StatelessWidget {
  const SnapNadeenApp({
    super.key,
    required this.filterService,
    required this.permissionService,
    required this.mediaStorageService,
  });

  final FilterService filterService;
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
        permissionService: permissionService,
        mediaStorageService: mediaStorageService,
      ),
    );
  }
}
