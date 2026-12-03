// lib/features/fun/presentation/widgets/espace_apaisement.dart
//
// Espace d'apaisement (item 4) : module léger affiché pendant le trajet
// d'approche du prestataire. Compose les mini-sondages communautaires et
// le panneau d'attente existant (blagues courtes, devinettes avec bouton
// « Voir la réponse », météo réelle). Aucun timer ni animation : tout est
// statique et peu gourmand. Ce module est FERMÉ automatiquement par
// l'écran de suivi dès que le conducteur passe sous les 100 m
// (voir ride_tracking_screen.dart).

import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';

import 'package:montotem/features/fun/presentation/widgets/panneau_attente.dart';
import 'package:montotem/features/fun/presentation/widgets/sondage_communaute.dart';

class EspaceApaisement extends StatelessWidget {
  const EspaceApaisement({super.key, this.position});

  /// Position du client : sert à la météo du panneau d'attente. Null :
  /// la météo affiche « Météo indisponible », le reste fonctionne.
  final LatLng? position;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SondageCommunaute(),
        const SizedBox(height: 10),
        PanneauAttente(position: position),
      ],
    );
  }
}
