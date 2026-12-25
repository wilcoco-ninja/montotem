import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/core/utils/travel_fee.dart';
import 'package:montotem/core/widgets/app_ui.dart';
import 'package:montotem/core/widgets/metier_icon.dart';
import 'package:montotem/features/tracking/data/public_atelier_service.dart';
import 'package:montotem/features/tracking/domain/atelier_models.dart';

const _libellesCarburant = <String, String>{
  'essence': 'Essence',
  'gasoil': 'Gasoil',
  'gpl': 'GPL',
};

/// Section « Étagère de l'atelier » affichée au client sur la fiche d'un
/// prestataire : pièces de rechange notées par le pro (nom, véhicules
/// compatibles, prix FCFA), filtre par type de véhicule, état de stock
/// (disponible × N / étagère vide / pièce manquante déclarée) et, pour les
/// stations-service, litres max + prix du litre par type de carburant.
///
/// La section s'efface silencieusement si la fonctionnalité est désactivée
/// (kill switch), si l'étagère du pro est vide, ou si le visiteur n'est pas
/// connecté (RLS phase 1 : lecture réservée aux connectés).
class AtelierEtagerePubliqueSection extends StatefulWidget {
  const AtelierEtagerePubliqueSection({super.key, required this.providerId});

  final String providerId;

  @override
  State<AtelierEtagerePubliqueSection> createState() =>
      _AtelierEtagerePubliqueSectionState();
}

class _AtelierEtagerePubliqueSectionState
    extends State<AtelierEtagerePubliqueSection> {
  final _service = PublicAtelierService();
  late Future<AtelierEtagerePublique> _etagere;
  StreamSubscription<AuthState>? _authSubscription;

  /// Filtre courant par type de véhicule (null = « Tous »).
  String? _filtre;

  @override
  void initState() {
    super.initState();
    _etagere = _service.charger(widget.providerId);
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((
      state,
    ) {
      if (state.event != AuthChangeEvent.signedIn &&
          state.event != AuthChangeEvent.signedOut) {
        return;
      }
      if (!mounted) return;
      setState(() {
        _etagere = _service.charger(widget.providerId);
      });
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AtelierEtagerePublique>(
      future: _etagere,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SkeletonBox(height: 72);
        }
        if (snap.hasError) {
          return ErrorState(
            message: messageErreurUtilisateur(
              context,
              snap.error!,
              source: 'PublicAtelier',
            ),
            onRetry: () {
              setState(() {
                _etagere = _service.charger(widget.providerId);
              });
            },
          );
        }
        final etagere = snap.data;
        if (etagere == null || !etagere.active || etagere.estVide) {
          return const SizedBox.shrink();
        }
        return _contenu(etagere);
      },
    );
  }

  Widget _contenu(AtelierEtagerePublique etagere) {
    final scheme = Theme.of(context).colorScheme;
    final onSurface = scheme.onSurface;
    final secondaire = onSurface.withValues(alpha: 0.65);
    const ambre = AppTheme.warningColor;
    final types = etagere.typesVehiculePresents;
    final affichees = etagere.piecesPourType(_filtre ?? 'tous');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        const SectionTitle('Étagère de l\'atelier'),
        Text(
          'Pièces de rechange notées par ce professionnel — il fixe '
          'librement ses prix.',
          style: TextStyle(fontSize: 12.5, color: secondaire),
        ),
        if (types.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Tous'),
                selected: _filtre == null,
                onSelected: (_) => setState(() => _filtre = null),
                visualDensity: VisualDensity.compact,
              ),
              for (final t in types)
                ChoiceChip(
                  label: Text(labelTypeVehicule(t)),
                  selected: _filtre == t,
                  onSelected: (_) => setState(() => _filtre = t),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (affichees.isEmpty)
          Text(
            'Aucune pièce de rechange pour ce véhicule sur son étagère.',
            style: TextStyle(color: secondaire),
          )
        else
          SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < affichees.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _lignePiece(affichees[i], ambre),
                ],
              ],
            ),
          ),
        if (etagere.carburants.isNotEmpty) ...[
          const SizedBox(height: 14),
          const SectionTitle('Carburant disponible'),
          SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < etagere.carburants.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _ligneCarburant(etagere.carburants[i]),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _lignePiece(AtelierPieceStock item, Color ambre) {
    final scheme = Theme.of(context).colorScheme;
    final onSurface = scheme.onSurface;
    final secondaire = onSurface.withValues(alpha: 0.6);

    Widget etat;
    if (item.manquante) {
      etat = Text(
        "Le pro n'a pas ce rechange",
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: ambre,
        ),
      );
    } else if (item.quantite <= 0) {
      etat = Text(
        'Étagère vide pour cette pièce',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: ambre,
        ),
      );
    } else {
      etat = Text(
        'Disponible × ${item.quantite}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: scheme.secondary,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.piece.nom,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  labelTypesVehicule(item.piece.typesVehicule),
                  style: TextStyle(fontSize: 12, color: secondaire),
                ),
                const SizedBox(height: 2),
                etat,
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            item.prixFcfa <= 0 ? 'Sur devis' : TravelFee.fcfa(item.prixFcfa),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: item.prixFcfa <= 0 ? secondaire : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ligneCarburant(StationCarburant c) {
    final secondaire = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          const MetierIcon("Station d'essence", size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _libellesCarburant[c.typeCarburant] ?? c.typeCarburant,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  "Jusqu'à ${c.litresMax} L par commande",
                  style: TextStyle(fontSize: 12, color: secondaire),
                ),
              ],
            ),
          ),
          Text(
            '${TravelFee.fcfa(c.prixLitreFcfa)}/L',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
