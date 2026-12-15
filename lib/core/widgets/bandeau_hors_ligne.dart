import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../offline/outbox_service.dart';
import '../theme/app_colors.dart';

/// Bandeau « résilience hors ligne » pour les actions associées au compte.
///
/// Principes respectés :
///  - divulgation progressive : le bandeau N'APPARAÎT que s'il y a des
///    actions en attente (compteur > 0) ; sinon il disparaît entièrement ;
///  - non bloquant : il n'intercepte aucun geste et n'occupe qu'une
///    fine bande sous les bannières contextuelles ;
///  - les actions qui atteignent la limite d'essais proposent une relance.
///
/// À poser au-dessus d'une carte ou sous la barre de statut d'un cockpit.
class BandeauHorsLigne extends StatefulWidget {
  const BandeauHorsLigne({super.key});

  @override
  State<BandeauHorsLigne> createState() => _BandeauHorsLigneState();
}

class _BandeauHorsLigneState extends State<BandeauHorsLigne> {
  StreamSubscription<int>? _souscription;
  int _attente = 0;
  int _echecsManuels = 0;
  bool _reessaiEnCours = false;

  @override
  void initState() {
    super.initState();
    final outbox = OutboxService.instance;
    _attente = outbox.nombreEnAttente();
    _echecsManuels = outbox.nombreEchecsManuels();
    _souscription = outbox.nombreAttenteStream.listen((n) {
      if (mounted) {
        setState(() {
          _attente = n;
          _echecsManuels = outbox.nombreEchecsManuels();
        });
      }
    });
  }

  @override
  void dispose() {
    unawaited(_souscription?.cancel());
    super.dispose();
  }

  Future<void> _reessayer() async {
    setState(() => _reessaiEnCours = true);
    try {
      await OutboxService.instance.reessayerTousManuellement();
    } on OutboxException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _reessaiEnCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Divulgation progressive : rien en attente = aucun bruit visuel.
    if (_attente <= 0) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final sombre = Theme.of(context).brightness == Brightness.dark;
    final encre = scheme.onSurface;
    final accent = sombre ? AppColors.amberTextDark : AppColors.amberText;

    return Material(
      color: scheme.surface.withValues(alpha: 0.94),
      elevation: 2,
      shadowColor: accent.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.55)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Icon(Icons.cloud_sync_rounded, size: 18, color: accent),
            const SizedBox(width: 9),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: encre,
                    height: 1.3,
                  ),
                  children: [
                    TextSpan(
                      text: _attente == 1
                          ? '1 action en attente d’envoi'
                          : '$_attente actions en attente d’envoi',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: encre,
                      ),
                    ),
                    TextSpan(
                      text: _echecsManuels > 0
                          ? ' — $_echecsManuels action(s) nécessitent un '
                                'nouvel essai manuel.'
                          : ' — enregistrée(s) sur votre téléphone. '
                                'Elles partiront dès le retour du réseau ; '
                                'continuez à utiliser l’app.',
                    ),
                  ],
                ),
              ),
            ),
            if (_echecsManuels > 0)
              TextButton(
                onPressed: _reessaiEnCours ? null : _reessayer,
                child: _reessaiEnCours
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Réessayer'),
              ),
          ],
        ),
      ),
    );
  }
}
