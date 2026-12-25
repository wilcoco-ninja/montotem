import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'package:montotem/core/flavor/app_flavor.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/totem_palette.dart';

/// Surface de frappe minimale des boutons SOS (dp).
const double _sosMinTap = 52;

RoundedRectangleBorder get _sosShape =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));

/// Bouton SOS pour les barres d'application (≥ 52 dp, texte 19 px gras :
/// blanc sur #D32F2F = 4,98:1, AAA « gros texte »). [type] ouvre directement
/// les questions d'une situation (ex. `accident`) via `/sos?type=…`.
class SosAppBarButton extends StatelessWidget {
  const SosAppBarButton({super.key, this.type});

  final String? type;

  String get _cible => type == null ? '/sos' : '/sos?type=$type';

  @override
  Widget build(BuildContext context) {
    // La barre d'application a une hauteur fixe : on borne l'agrandissement
    // du texte de CE bouton pour qu'il ne déborde jamais.
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 1,
      maxScaleFactor: 1.2,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Semantics(
          button: true,
          label: 'Urgence SOS. Ouvrir les secours',
          excludeSemantics: true,
          onTap: () => context.push(_cible),
          child: FilledButton.icon(
            onPressed: () => context.push(_cible),
            icon: const Icon(Icons.emergency_rounded, size: 24),
            label: const Text('SOS'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.emergency,
              foregroundColor: AppColors.surfaceLight,
              minimumSize: const Size(96, _sosMinTap),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: _sosShape,
              elevation: 2,
              textStyle: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grande bannière SOS pour les pages d'accueil.
/// Fond rouge profond : tout le texte blanc atteint 7,85:1 (AAA).
class SosBanner extends StatelessWidget {
  const SosBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Semantics(
      button: true,
      label: 'Urgence vitale. Accident, pompiers, police, ambulance. Ouvrir le SOS',
      excludeSemantics: true,
      onTap: () => context.push('/sos'),
      child: Material(
        color: AppColors.emergencyStrong,
        elevation: 4,
        shadowColor: AppColors.emergencyStrong.withValues(alpha: 0.5),
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => context.push('/sos'),
          child: const Padding(
            padding: EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(
                  Icons.emergency_rounded,
                  color: AppColors.surfaceLight,
                  size: 44,
                ),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Urgence vitale ?',
                        style: TextStyle(
                          color: AppColors.surfaceLight,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Accident, pompiers, police, ambulance : appuyez ici',
                        style: TextStyle(
                          color: AppColors.surfaceLight,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.surfaceLight,
                  size: 32,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lien SOS pour les écrans de connexion et d'inscription (≥ 52 dp,
/// rouge profond AAA : 7,25:1 sur fond clair).
class SosLink extends StatelessWidget {
  const SosLink({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TextButton.icon(
      onPressed: () => context.push('/sos'),
      icon: const Icon(Icons.emergency_rounded, size: 24),
      label: const Text('Urgence ? SOS'),
      style: TextButton.styleFrom(
        foregroundColor: dark
            ? AppColors.emergencyTextDark
            : AppColors.emergencyStrong,
        minimumSize: const Size(64, _sosMinTap),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
      ),
    );
  }
}

/// Pastille SOS flottante globale, montée uniquement pour client et driver.
///
/// - se masque sur les parcours SOS et d'urgence ;
/// - se masque sur l'accueil cartographique, où l'urgence est dans l'assistant ;
/// - se masque quand le clavier est ouvert ;
/// - se déplace verticalement au glisser (pour ne rien cacher d'important) ;
/// - ne dépend PAS du contexte GoRouter (placée au-dessus du Navigator,
///   dans `MaterialApp.router(builder: …)`) : la navigation passe par [onSos].
class SosOverlay extends StatefulWidget {
  const SosOverlay({
    super.key,
    required this.child,
    required this.routerListenable,
    required this.currentPath,
    required this.onSos,
    this.hiddenPrefixes = const [
      '/sos',
      '/emergency',
      '/survie',
      '/assistant/panne',
    ],
    this.hiddenPaths = const ['/assistant'],
  });

  final Widget child;

  /// Ex. `AppRouter.router.routerDelegate` (notifie à chaque navigation).
  final Listenable routerListenable;

  /// Ex. `() => AppRouter.router.routerDelegate.currentConfiguration.uri.path`
  final String Function() currentPath;

  /// Ex. `() => AppRouter.router.push('/sos')`
  final VoidCallback onSos;

  final List<String> hiddenPrefixes;
  final List<String> hiddenPaths;

  @override
  State<SosOverlay> createState() => _SosOverlayState();
}

Widget wrapWithSosOverlayForFlavor({
  required AppFlavor flavor,
  required Widget child,
  required Listenable routerListenable,
  required String Function() currentPath,
  required VoidCallback onSos,
}) {
  if (flavor != AppFlavor.client && flavor != AppFlavor.driver) return child;
  return SosOverlay(
    routerListenable: routerListenable,
    currentPath: currentPath,
    onSos: onSos,
    child: child,
  );
}

class _SosOverlayState extends State<SosOverlay> {
  final GlobalKey _overlayStackKey = GlobalKey();
  double _topOffset = 0;
  double? _sheetTop;
  bool _navigationEnCours = false;

  static const double _size = 64;
  static const double _edgeGap = 12;

  bool _masque(String path) =>
      widget.hiddenPaths.contains(path) ||
      widget.hiddenPrefixes.any((p) => path == p || path.startsWith('$p/'));

  bool _onSheetExtent(DraggableScrollableNotification notification) {
    final sheetRender = notification.context.findRenderObject();
    final overlayRender = _overlayStackKey.currentContext?.findRenderObject();
    if (sheetRender is! RenderBox ||
        overlayRender is! RenderBox ||
        !sheetRender.hasSize ||
        !overlayRender.hasSize) {
      return false;
    }

    final globalTop = sheetRender.localToGlobal(Offset.zero).dy;
    final sheetTop = overlayRender.globalToLocal(Offset(0, globalTop)).dy;
    if (_sheetTop == sheetTop) return false;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sheetTop == sheetTop) return;
      setState(() {
        _sheetTop = sheetTop;
        _topOffset = _topOffset.clamp(0, _maxTopOffset()).toDouble();
      });
    });
    return false;
  }

  double _maxTopOffset() {
    final safe = MediaQuery.paddingOf(context);
    final viewport = MediaQuery.sizeOf(context).height;
    final topLimit = math.min(
      viewport - safe.bottom - _size - _edgeGap,
      (_sheetTop ?? double.infinity) - _size - _edgeGap,
    );
    return math.max(0, topLimit - safe.top - _edgeGap).toDouble();
  }

  void _ouvrirSos() {
    if (_navigationEnCours) return;
    _navigationEnCours = true;
    try {
      widget.onSos();
    } catch (error, stackTrace) {
      _signalerEchecNavigation(
        'Ouverture de la route SOS impossible',
        error: error,
        stackTrace: stackTrace,
      );
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final path = widget.currentPath();
        if (path != '/sos' && !path.startsWith('/sos/')) {
          _signalerEchecNavigation(
            'La navigation SOS a abouti sur $path au lieu de /sos',
          );
          return;
        }
        _navigationEnCours = false;
      } catch (error, stackTrace) {
        _signalerEchecNavigation(
          'Vérification de la navigation SOS impossible',
          error: error,
          stackTrace: stackTrace,
        );
      }
    });
  }

  void _signalerEchecNavigation(
    String detail, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    _navigationEnCours = false;
    developer.log(
      detail,
      error: error,
      stackTrace: stackTrace,
      name: 'SosOverlay',
    );
    if (!mounted) return;
    final locale = Localizations.maybeLocaleOf(context) ?? const Locale('fr');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocaleCatalog.text(locale, 'sosNavigationFailed')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: _overlayStackKey,
      children: [
        NotificationListener<DraggableScrollableNotification>(
          onNotification: _onSheetExtent,
          child: widget.child,
        ),
        Positioned.fill(
          child: AnimatedBuilder(
            animation: widget.routerListenable,
            builder: (context, _) {
              String path;
              try {
                path = widget.currentPath();
              } catch (_) {
                path = '/';
              }
              final clavier = MediaQuery.viewInsetsOf(context).bottom > 0;
              if (_masque(path) || clavier) return const SizedBox.shrink();

              return LayoutBuilder(
                builder: (context, c) {
                  final safe = MediaQuery.paddingOf(context);
                  final minTop = safe.top + _edgeGap;
                  final maxOffset = math
                      .max(
                        0,
                        math.min(
                              c.maxHeight - safe.bottom - _size - _edgeGap,
                              (_sheetTop ?? double.infinity) - _size - _edgeGap,
                            ) -
                            minTop,
                      )
                      .toDouble();
                  final top =
                      minTop + _topOffset.clamp(0, maxOffset).toDouble();

                  return Stack(
                    children: [
                      Positioned(
                        right: 10,
                        top: top,
                        child: _SosFab(
                          onTap: _ouvrirSos,
                          onDrag: (dy) => setState(() {
                            _topOffset = (_topOffset + dy)
                                .clamp(0, maxOffset)
                                .toDouble();
                          }),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SosFab extends StatelessWidget {
  const _SosFab({required this.onTap, required this.onDrag});

  final VoidCallback onTap;
  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) {
    // Taille de texte figée : le cercle de 64 dp doit toujours contenir « SOS ».
    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 1,
      maxScaleFactor: 1,
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
        child: Semantics(
          key: const Key('sos_floating_button'),
          button: true,
          label: 'Urgence SOS. Ouvrir les secours',
          excludeSemantics: true,
          onTap: onTap,
          child: Material(
            color: AppColors.emergency,
            elevation: 8,
            shadowColor: Totem.nuit.withValues(alpha: 0.5),
            shape: const CircleBorder(
              side: BorderSide(color: AppColors.surfaceLight, width: 3),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                HapticFeedback.mediumImpact();
                onTap();
              },
              child: const SizedBox(
                width: _SosOverlayState._size,
                height: _SosOverlayState._size,
                child: Center(
                  child: Text(
                    'SOS',
                    style: TextStyle(
                      color: AppColors.surfaceLight,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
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
