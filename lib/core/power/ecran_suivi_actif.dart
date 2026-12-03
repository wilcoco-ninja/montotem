import 'dart:async';
import 'dart:developer' as developer;

import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Écran toujours allumé + mode « tamisé » pendant le suivi sur la carte.
///
/// Pendant qu'un client suit sa course ou qu'un conducteur roule, l'écran
/// doit rester allumé en continu (verrouillage logiciel Wakelock) sans vider
/// la batterie : après 10 secondes sans contact, un voile semi-transparent
/// baisse la luminosité perçue (mode Dimmed) ; le moindre doigt sur l'écran
/// rétablit instantanément l'affichage normal.
///
/// Le thème de l'application n'est pas touché : le voile est un simple
/// calque temporaire posé au-dessus du contenu, jamais une couleur du thème
/// (aucun noir absolu #000000 ajouté à la palette).
class EcranSuiviActif extends StatefulWidget {
  const EcranSuiviActif({
    super.key,
    required this.child,
    this.inactivite = const Duration(seconds: 10),
    this.opaciteVoile = 0.45,
  });

  /// Contenu suivi (carte, panneau, etc.).
  final Widget child;

  /// Durée d'inactivité avant le passage en mode tamisé.
  final Duration inactivite;

  /// Opacité du voile de baisse de luminosité (0 = pas de voile).
  final double opaciteVoile;

  @override
  State<EcranSuiviActif> createState() => _EcranSuiviActifState();
}

class _EcranSuiviActifState extends State<EcranSuiviActif>
    with WidgetsBindingObserver {
  Timer? _minuteur;
  bool _tamise = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _garderAllume();
    _reveiller();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Retour au premier plan : certains systèmes retirent le verrou
    // d'écran pendant l'arrière-plan, on le réarme et on éclaircit.
    if (state == AppLifecycleState.resumed) {
      _garderAllume();
      _reveiller();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minuteur?.cancel();
    try {
      unawaited(
        WakelockPlus.disable().catchError((Object e) {
          // Web ou plateforme sans support : l'écran s'éteint normalement.
          developer.log(
            'Libération wakelock',
            error: e,
            name: 'EcranSuiviActif',
          );
        }),
      );
    } catch (e) {
      developer.log('Libération wakelock', error: e, name: 'EcranSuiviActif');
    }
    super.dispose();
  }

  /// Contact détecté (ou reprise) : voile levé, écran maintenu allumé,
  /// compte à rebours d'inactivité relancé.
  void _reveiller() {
    _minuteur?.cancel();
    _minuteur = Timer(widget.inactivite, _tamiser);
    if (!_tamise) return;
    setState(() => _tamise = false);
  }

  void _tamiser() {
    if (!mounted || widget.opaciteVoile <= 0) return;
    setState(() => _tamise = true);
  }

  void _garderAllume() {
    try {
      unawaited(
        WakelockPlus.enable().catchError((Object e) {
          // Web, émulateur, plugin indisponible : on continue sans verrou.
          developer.log(
            'Activation wakelock',
            error: e,
            name: 'EcranSuiviActif',
          );
        }),
      );
    } catch (e) {
      developer.log('Activation wakelock', error: e, name: 'EcranSuiviActif');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _reveiller(),
      onPointerMove: (_) => _reveiller(),
      onPointerHover: (_) => _reveiller(),
      onPointerPanZoomUpdate: (_) => _reveiller(),
      onPointerSignal: (_) => _reveiller(),
      child: Stack(
        children: [
          widget.child,
          // Voile de baisse de luminosité : purement visuel, il laisse passer
          // tous les gestes (IgnorePointer) et disparaît en fondu.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _tamise ? widget.opaciteVoile : 0,
                duration: const Duration(milliseconds: 900),
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
