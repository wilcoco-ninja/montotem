import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/router/routes/admin_routes.dart';
import 'package:montotem/core/router/routes/shared_routes.dart';
import 'package:montotem/features/admin/data/admin_service.dart';
import 'package:montotem/features/admin/presentation/widgets/admin_style.dart';
import 'package:montotem/main.dart';

/// Console d'administration MonTotem (web).
///
/// La console s'ouvre directement sur la porte admin : /admin/login.
/// Seuls les comptes `admin` et `super_admin` peuvent y entrer (contrôlé
/// côté serveur par `is_admin`).
///
/// Lancement :
/// flutter run -d chrome -t lib/main_admin.dart `
///   --dart-define=SUPABASE_URL=https://PROJECT.supabase.co `
///   --dart-define=SUPABASE_PUBLISHABLE_KEY=PUBLIC_KEY
Future<void> main() async {
  final List<RouteBase> adminConsoleRoutes = <RouteBase>[
    ...sharedRoutes,
    ...adminRoutes,
  ];
  final adminTheme = AdminStyle.theme();
  await bootstrap(
    AppFlavor.admin,
    routes: adminConsoleRoutes,
    adminAccessVerifier: AdminService().verifierAccesConsole,
    initializeDeviceServices: false,
    lightTheme: adminTheme,
    darkTheme: adminTheme,
    themeMode: ThemeMode.dark,
  );
}
