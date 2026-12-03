import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show ValueListenable;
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
    this.arrete,
  });

  /// Contenu suivi (carte, panneau, etc.).
  final Widget child;

  /// Durée d'inactivité avant le passage en mode tamisé.
  final Duration inactivite;

  /// Opacité du voile de baisse de luminosité (0 = pas de voile).
  final double opaciteVoile;

  /// Le véhicule est-il à l'arrêt ? Côté travailleur (conducteur,
  /// prestataire en intervention), l'écran est alimenté par la vitesse GPS :
  /// en roulant, le voile est toujours levé (il faut voir la navigation) et
  /// le compte à rebours d'inactivité est gelé ; à l'arrêt, le voile revient
  /// après [inactivite] sans contact. Null (défaut) : comportement historique
  /// — le voile ne dépend que de l'inactivité tactile.
  final ValueListenable<bool>? arrete;

  @override
  State<EcranSuiviActif> createState() => _EcranSuiviActifState();
}

class _EcranSuiviActifState extends State<EcranSuiviActif>
    with WidgetsBindingObserver {
  Timer? _minuteur;
  bool _tamise = false;
  DateTime _dernierContact = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.arrete?.addListener(_surChangementArret);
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
    widget.arrete?.removeListener(_surChangementArret);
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
    _dernierContact = DateTime.now();
    _minuteur?.cancel();
    if (_enMouvement) return;
    _minuteur = Timer(widget.inactivite, _tamiser);
    if (!_tamise) return;
    setState(() => _tamise = false);
  }

  /// En roulant (signal GPS du travailleur), l'écran reste net : la
  /// navigation doit être lisible, le voile ne sert qu'à l'arrêt.
  bool get _enMouvement => !(widget.arrete?.value ?? true);

  /// Bascule arrêt / mouvement : en mouvement on lève le voile et on gèle le
  /// compte à rebours ; dès l'arrêt, on réarme le temps d'inactivité restant.
  void _surChangementArret() {
    if (_enMouvement) {
      _minuteur?.cancel();
      _minuteur = null;
      if (!_tamise) return;
      setState(() => _tamise = false);
      return;
    }
    final ecoule = DateTime.now().difference(_dernierContact);
    final reste = widget.inactivite - ecoule;
    _minuteur?.cancel();
    _minuteur = Timer(
      reste <= Duration.zero ? Duration.zero : reste,
      _tamiser,
    );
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
