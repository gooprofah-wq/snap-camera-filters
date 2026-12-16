import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';

/// Displayed when required camera/microphone permissions are not yet granted.
class PermissionGateView extends StatelessWidget {
  const PermissionGateView({
    super.key,
    required this.isPermanentlyDenied,
    required this.onRequestPermissions,
    required this.onOpenSettings,
  });

  final bool isPermanentlyDenied;
  final VoidCallback onRequestPermissions;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: AppTheme.snapYellow.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.snapYellow.withValues(alpha: 0.5),
                      width: 1.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.camera_alt_rounded,
                    color: AppTheme.snapYellow,
                    size: 42,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'تفعيل الكاميرا والمايكروفون',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isPermanentlyDenied
                      ? 'تم رفض صلاحية الكاميرا أو المايكروفون سابقاً. يرجى تفعيلها من إعدادات التطبيق لالتقاط الصور والفيديوهات.'
                      : 'نحتاج إلى صلاحية الكاميرا والمايكروفون لعرض الفلاتر الحية والتقاط الصور وتسجيل الفيديو.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 15,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: isPermanentlyDenied
                        ? onOpenSettings
                        : onRequestPermissions,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.snapYellow,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: Icon(
                      isPermanentlyDenied
                          ? Icons.settings_rounded
                          : Icons.check_circle_outline_rounded,
                    ),
                    label: Text(
                      isPermanentlyDenied
                          ? 'فتح إعدادات التطبيق'
                          : 'منح الصلاحيات',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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
