import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/atelier/domain/atelier_models.dart';

/// Données « Étagère atelier » : lecture directe des tables (RLS) et
/// écritures UNIQUEMENT via les RPC sécurisées de la migration
/// 20261107000001_atelier_etagere.sql (kill switch + audit côté serveur).
class AtelierException implements Exception {
  const AtelierException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Référentiel + étagère du pro courant (résultat de chargement).
class AtelierEtagere {
  const AtelierEtagere({
    required this.categories,
    required this.pieces,
    required this.carburants,
    required this.active,
    required this.estStation,
  });

  final List<AtelierCategorie> categories;
  final List<AtelierPieceStock> pieces;
  final List<StationCarburant> carburants;

  /// Kill switch `app_config.atelier_etagere_active` — lu ici pour l'affichage
  /// (bannière + édition désactivée) ; le SERVEUR reste la seule autorité
  /// (les RPC refusent tout si la clé vaut 0).
  final bool active;

  /// Le pro courant est une station-service (affiche le panneau carburant).
  final bool estStation;

  static const AtelierEtagere vide = AtelierEtagere(
    categories: [],
    pieces: [],
    carburants: [],
    active: false,
    estStation: false,
  );
}

class AtelierService {
  SupabaseClient get _sb => Supabase.instance.client;

  String? get currentUserId => _sb.auth.currentUser?.id;

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw AtelierException(_message(e));
    } on AtelierException {
      rethrow;
    } catch (_) {
      throw const AtelierException(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
      );
    }
  }

  /// Traduit les erreurs SQL en messages français clairs.
  String _message(PostgrestException e) {
    final m = e.message;
    if (m.contains('désactivée')) {
      return 'La fonctionnalité étagère est actuellement désactivée.';
    }
    if (m.contains('non autorisée')) {
      return 'Cette pièce ne vous appartient pas.';
    }
    if (m.contains('inconnue')) {
      return 'Pièce introuvable sur votre étagère.';
    }
    if (m.contains('Quantité invalide')) {
      return 'Quantité invalide (0 à 10 000).';
    }
    if (m.contains('Prix invalide')) return 'Prix invalide.';
    if (m.contains('Types de véhicule invalides')) {
      return 'Choisissez au moins un type de véhicule.';
    }
    if (m.contains('Nom de pièce invalide')) {
      return 'Nom de pièce invalide (1 à 80 caractères).';
    }
    if (m.contains('Litres max invalides')) {
      return 'Litres max invalides (1 à 100 000).';
    }
    if (m.contains('Stock insuffisant')) {
      return 'Stock insuffisant sur votre étagère pour cette quantité.';
    }
    if (m.contains('pendant l\'intervention') ||
        m.contains("pendant l'intervention")) {
      return 'Possible uniquement pendant l\'intervention.';
    }
    if (m.contains('Mission inconnue')) {
      return 'Mission inconnue ou qui ne vous est pas assignée.';
    }
    if (m.contains('Pièce absente de votre étagère')) {
      return 'Cette pièce n\'est pas sur votre étagère.';
    }
    if (m.contains('trop grande') || m.contains('non consommée')) {
      return 'Quantité à rendre supérieure à la quantité consommée.';
    }
    if (m.contains('Quantité utilisée invalide') ||
        m.contains('Quantité à rendre invalide')) {
      return 'Quantité invalide.';
    }
    if (m.contains('Type de carburant invalide')) {
      return 'Type de carburant invalide.';
    }
    return 'Opération refusée : $m';
  }

  /// Charge rayons, étagère du pro, carburants et kill switch.
  Future<AtelierEtagere> charger() => _run(() async {
    final uid = currentUserId;
    if (uid == null) {
      throw const AtelierException('Session expirée. Reconnectez-vous.');
    }

    final res = await Future.wait([
      _sb
          .from('atelier_categories')
          .select('id, code, nom, duree_max_minutes, ordre')
          .order('ordre'),
      _sb
          .from('atelier_pieces')
          .select('id, categorie_id, nom, types_vehicule, proprietaire_id')
          .order('nom'),
      _sb
          .from('atelier_stock')
          .select('piece_id, quantite, prix_fcfa, manquante')
          .eq('provider_id', uid),
      _sb
          .from('station_carburants')
          .select('type_carburant, litres_max, prix_litre_fcfa')
          .eq('provider_id', uid)
          .order('type_carburant'),
      _sb
          .from('app_config')
          .select('key, value_int')
          .eq('key', 'atelier_etagere_active'),
      _sb.from('providers').select('provider_kind').eq('id', uid).limit(1),
    ]);

    final categories = (res[0] as List)
        .whereType<Map<String, dynamic>>()
        .map((r) => Map<String, dynamic>.from(r))
        .map(AtelierCategorie.fromJson)
        .toList(growable: false);

    final stockParPiece = <String, Map<String, dynamic>>{
      for (final r in (res[2] as List).whereType<Map<String, dynamic>>())
        r['piece_id'] as String: Map<String, dynamic>.from(r),
    };

    final pieces = (res[1] as List)
        .whereType<Map<String, dynamic>>()
        .map((r) => Map<String, dynamic>.from(r))
        .map(AtelierPiece.fromJson)
        .map((p) => AtelierPieceStock.fusionner(p, stockParPiece[p.id]))
        .toList(growable: false);

    final carburants = (res[3] as List)
        .whereType<Map<String, dynamic>>()
        .map((r) => Map<String, dynamic>.from(r))
        .map(StationCarburant.fromJson)
        .toList(growable: false);

    final active = (res[4] as List).whereType<Map<String, dynamic>>().any(
      (r) => (r['value_int'] as num?)?.toInt() == 1,
    );

    final kinds = (res[5] as List)
        .whereType<Map<String, dynamic>>()
        .map((r) => r['provider_kind'] as String?)
        .whereType<String>()
        .toList(growable: false);

    return AtelierEtagere(
      categories: categories,
      pieces: pieces,
      carburants: carburants,
      active: active,
      estStation: kinds.firstOrNull == 'station',
    );
  });

  /// Le pro note quantité, prix et (dés)activation « pièce manquante ».
  Future<void> ajusterStock({
    required String pieceId,
    required int quantite,
    required int prixFcfa,
    required bool manquante,
  }) => _run(
    () => _sb.rpc(
      'atelier_stock_ajuster',
      params: {
        'p_piece_id': pieceId,
        'p_quantite': quantite,
        'p_prix_fcfa': prixFcfa,
        'p_manquante': manquante,
      },
    ),
  );

  /// Le pro consomme une pièce (l'étagère diminue, 0 = manquante côté serveur).
  Future<void> consommerStock({
    required String pieceId,
    required int quantite,
  }) => _run(
    () => _sb.rpc(
      'atelier_stock_consommer',
      params: {'p_piece_id': pieceId, 'p_quantite': quantite},
    ),
  );

  /// Catalogue hybride : création d'une pièce personnalisée (retourne son id).
  Future<String> creerPiecePersonnalisee({
    required String nom,
    required String categorieId,
    required List<String> typesVehicule,
    required int quantite,
    required int prixFcfa,
  }) => _run(() async {
    final id = await _sb.rpc(
      'atelier_piece_personnalisee_creer',
      params: {
        'p_nom': nom,
        'p_categorie_id': categorieId,
        'p_types_vehicule': typesVehicule,
        'p_quantite': quantite,
        'p_prix_fcfa': prixFcfa,
      },
    );
    return id as String;
  });

  /// Suppression d'une pièce PERSONNALISÉE (le serveur refuse les standard).
  Future<void> supprimerPiecePersonnalisee({required String pieceId}) => _run(
    () => _sb.rpc(
      'atelier_piece_personnalisee_supprimer',
      params: {'p_piece_id': pieceId},
    ),
  );

  /// Station-service : litres max + prix du litre pour un type de carburant.
  Future<void> definirCarburant({
    required String typeCarburant,
    required int litresMax,
    required int prixLitreFcfa,
  }) => _run(
    () => _sb.rpc(
      'station_carburant_definir',
      params: {
        'p_type_carburant': typeCarburant,
        'p_litres_max': litresMax,
        'p_prix_litre_fcfa': prixLitreFcfa,
      },
    ),
  );

  /// Étagère publique d'un pro — vue CLIENT sur le profil (lecture seule,
  /// RLS phase 1 : connectés uniquement ; visiteurs non connectés → erreur
  /// que la section masque proprement). Ne renvoie que les pièces notées
  /// par ce pro (lignes de stock) et ses capacités carburant s'il est
  /// station.
  Future<AtelierEtagerePublique> chargerPublique(String providerId) =>
      _run(() async {
        final res = await Future.wait([
          _sb
              .from('atelier_pieces')
              .select('id, categorie_id, nom, types_vehicule, proprietaire_id')
              .order('nom'),
          _sb
              .from('atelier_stock')
              .select('piece_id, quantite, prix_fcfa, manquante')
              .eq('provider_id', providerId),
          _sb
              .from('station_carburants')
              .select('type_carburant, litres_max, prix_litre_fcfa')
              .eq('provider_id', providerId)
              .order('type_carburant'),
          _sb
              .from('app_config')
              .select('key, value_int')
              .eq('key', 'atelier_etagere_active'),
        ]);

        final pieces = (res[0] as List)
            .whereType<Map<String, dynamic>>()
            .map((r) => Map<String, dynamic>.from(r))
            .map(AtelierPiece.fromJson)
            .toList(growable: false);

        final stockParPiece = (res[1] as List)
            .whereType<Map<String, dynamic>>()
            .map((r) => Map<String, dynamic>.from(r))
            .toList(growable: false);

        final carburants = (res[2] as List)
            .whereType<Map<String, dynamic>>()
            .map((r) => Map<String, dynamic>.from(r))
            .map(StationCarburant.fromJson)
            .toList(growable: false);

        final active = (res[3] as List).whereType<Map<String, dynamic>>().any(
          (r) => (r['value_int'] as num?)?.toInt() == 1,
        );

        return AtelierEtagerePublique.fusionner(
          pieces: pieces,
          stockParPiece: stockParPiece,
          carburants: carburants,
          active: active,
        );
      });

  /// Pièces consignées sur une mission (client et pro de la mission,
  /// via la RLS de la migration 20261107000002), avec leur nom résolu.
  Future<List<AtelierMissionPiece>> piecesMission(String missionId) => _run(
    () async {
      final rows = await _sb
          .from('atelier_mission_pieces')
          .select('mission_id, piece_id, quantite, prix_unitaire_fcfa')
          .eq('mission_id', missionId)
          .order('created_at');
      final lignes = rows
          .map<AtelierMissionPiece>(
            (r) => AtelierMissionPiece.fromJson(Map<String, dynamic>.from(r)),
          )
          .toList(growable: false);
      if (lignes.isEmpty) return lignes;

      final noms = await _sb
          .from('atelier_pieces')
          .select('id, nom')
          .inFilter('id', lignes.map((p) => p.pieceId).toList(growable: false));
      final nomsParId = <String, String>{
        for (final r in noms.whereType<Map<String, dynamic>>())
          r['id'] as String: r['nom'] as String,
      };
      return lignes
          .map(
            (p) => AtelierMissionPiece(
              missionId: p.missionId,
              pieceId: p.pieceId,
              quantite: p.quantite,
              prixUnitaireFcfa: p.prixUnitaireFcfa,
              nom: nomsParId[p.pieceId],
            ),
          )
          .toList(growable: false);
    },
  );

  /// Le pro déclare une pièce utilisée sur SA mission : le serveur vérifie
  /// le stock et déduit immédiatement (l'étagère diminue automatiquement).
  Future<void> utiliserPieceMission({
    required String missionId,
    required String pieceId,
    required int quantite,
  }) => _run(
    () => _sb.rpc(
      'atelier_mission_piece_ajouter',
      params: {
        'p_mission': missionId,
        'p_piece_id': pieceId,
        'p_quantite': quantite,
      },
    ),
  );

  /// Correction d'erreur : le pro rend une pièce à son étagère (avant la
  /// fin du travail uniquement, côté serveur).
  Future<void> rendrePieceMission({
    required String missionId,
    required String pieceId,
    required int quantite,
  }) => _run(
    () => _sb.rpc(
      'atelier_mission_piece_retirer',
      params: {
        'p_mission': missionId,
        'p_piece_id': pieceId,
        'p_quantite': quantite,
      },
    ),
  );
}
