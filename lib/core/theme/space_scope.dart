import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/flavor/app_flavor.dart';

import 'app_space.dart';
import 'space_theme.dart';

/// Espace courant (client / prestataire / admin) pour les widgets en dessous.
class SpaceScope extends InheritedWidget {
  const SpaceScope({super.key, required this.space, required super.child});

  final AppSpace space;

  /// Client par défaut si aucun espace n'est déclaré au-dessus.
  static AppSpace of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SpaceScope>()?.space ??
      AppSpace.client;

  @override
  bool updateShouldNotify(SpaceScope oldWidget) => oldWidget.space != space;
}

Uri _currentUri(GoRouter router) {
  try {
    return router.routerDelegate.currentConfiguration.uri;
  } catch (_) {
    return Uri();
  }
}

/// Applique le thème de l'espace correspondant à la route affichée.
/// À placer autour du Navigator, dans `MaterialApp.router(builder: ...)`.
class SpaceThemed extends StatelessWidget {
  const SpaceThemed({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final platform = MediaQuery.platformBrightnessOf(context);
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final uri = _currentUri(router);
        final space = AppSpaces.fromUri(
          uri,
          fallback: AppFlavor.current.space,
        );
        return SpaceScope(
          space: space,
          child: Theme(data: SpaceTheme.of(space, platform), child: child),
        );
      },
    );
  }
}

/// Fond plein écran qui suit l'espace.
class SpaceBackdrop extends StatelessWidget {
  const SpaceBackdrop({
    super.key,
    required this.router,
    required this.color,
    required this.child,
  });

  final GoRouter router;

  /// Conservé pour compatibilité ; la couleur suit désormais le thème actif.
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final platform = MediaQuery.platformBrightnessOf(context);
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final space = AppSpaces.fromUri(
          _currentUri(router),
          fallback: AppFlavor.current.space,
        );
        return ColoredBox(
          color: SpaceTheme.of(space, platform).scaffoldBackgroundColor,
          child: child,
        );
      },
    );
  }
}
