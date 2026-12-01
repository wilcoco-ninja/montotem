import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

/// Données « Mon lieu de travail » (phase Lieux & Outillage + R6, point E).
///
/// Deux façons légitimes d'exercer son métier — au même titre l'une que
/// l'autre :
///  - « J'ai un atelier, un garage ou une boutique » → lieu FIXE
///    (adresse ou repère local + coordonnées GPS) ;
///  - « Je me déplace chez le client » → lieu MOBILE (rayon de déplacement,
///    borné par le serveur via app_config).
/// Les deux peuvent être cumulés. AUCUN texte ne suggère qu'un local serait
/// obligatoire : un pro sans local mais équipé est reconnu au même titre.
///
/// Écritures UNIQUEMENT via les RPC sécurisées (migrations
/// 20261108000009/10/11 : pro_declarer_lieu / pro_modifier_lieu /
/// pro_supprimer_lieu, flag `pro.lieux_outillage.enabled`, idempotence par
/// client_request_id, refus d'un prestataire suspendu). Une modification ou
/// re-déclaration ramène le statut à « déclaré » (la vérification doit être
/// refaite par le personnel).
class ProLieuException implements Exception {
  const ProLieuException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ProLieuReseauException extends ProLieuException {
  const ProLieuReseauException(super.message);
}

/// Un lieu déclaré du prestataire.
class ProLieu {
  const ProLieu({
    required this.id,
    required this.type,
    required this.libelle,
    this.adresseTexte,
    this.repereLocal,
    this.latitude,
    this.longitude,
    this.rayonKm,
    this.statut = 'declare',
    this.motifRefus,
  });

  factory ProLieu.fromJson(Map<String, dynamic> j) => ProLieu(
    id: j['id'] as String,
    type: (j['type'] as String?) ?? 'fixe',
    libelle: (j['libelle'] as String?) ?? '',
    adresseTexte: j['adresse_texte'] as String?,
    repereLocal: j['repere_local'] as String?,
    latitude: (j['latitude'] as num?)?.toDouble(),
    longitude: (j['longitude'] as num?)?.toDouble(),
    rayonKm: (j['rayon_deplacement_km'] as num?)?.toInt(),
    statut: (j['statut'] as String?) ?? 'declare',
    motifRefus: j['motif_refus'] as String?,
  );

  final String id;

  /// 'fixe' | 'mobile'
  final String type;
  final String libelle;
  final String? adresseTexte;
  final String? repereLocal;
  final double? latitude;
  final double? longitude;
  final int? rayonKm;

  /// 'declare' | 'verifie' | 'refuse'
  final String statut;
  final String? motifRefus;

  bool get estFixe => type == 'fixe';
  bool get estVerifie => statut == 'verifie';
  bool get estRefuse => statut == 'refuse';

  String get libelleStatut => switch (statut) {
    'verifie' => 'Vérifié par notre équipe',
    'refuse' => 'Refusé',
    _ => 'Déclaré — en attente de vérification',
  };
}

class ProLieuService {
  ProLieuService({String? Function()? uidProvider})
    : _uidProvider = uidProvider ?? _supabaseUid;

  static String? _supabaseUid() =>
      Supabase.instance.client.auth.currentUser?.id;

  final String? Function() _uidProvider;

  SupabaseClient get _sb => Supabase.instance.client;

  String? get currentUserId => _uidProvider();

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw ProLieuException(_message(e.message));
    } on ProLieuException {
      rethrow;
    } catch (e) {
      developer.log('Erreur pro lieu', error: e, name: 'ProLieu');
      throw const ProLieuReseauException(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
      );
    }
  }

  String _message(String m) {
    if (m.contains('lieux et outillage est actuellement désactivée')) {
      return 'La fonctionnalité lieux est actuellement désactivée.';
    }
    if (m.contains('Compte suspendu')) {
      return 'Votre compte est suspendu : contactez notre équipe.';
    }
    if (m.contains('Lieu inconnu')) {
      return 'Lieu inconnu.';
    }
    if (m.contains('adresse ou un repère')) {
      return 'Un lieu fixe demande une adresse ou un repère local.';
    }
    if (m.contains('coordonnées')) {
      return 'Coordonnées manquantes : capturez votre position GPS.';
    }
    if (m.contains('Rayon de déplacement')) {
      return 'Rayon de déplacement invalide.';
    }
    if (m.contains('Coordonnées hors')) {
      return 'Position hors de la zone desservie.';
    }
    if (m.contains('Non connecté')) {
      return 'Session expirée. Reconnectez-vous.';
    }
    if (m.contains('Réservé aux prestataires')) {
      return 'Réservé aux prestataires.';
    }
    return 'Opération refusée : $m';
  }

  /// Mes lieux déclarés (RLS : propriétaire uniquement).
  Future<List<ProLieu>> chargerMesLieux() => _run(() async {
    final uid = currentUserId;
    if (uid == null) {
      throw const ProLieuException('Session expirée. Reconnectez-vous.');
    }
    final res = await _sb.from('pro_lieu').select().eq('provider_id', uid);
    return (res as List)
        .whereType<Map<String, dynamic>>()
        .map((r) => Map<String, dynamic>.from(r))
        .map(ProLieu.fromJson)
        .toList(growable: false);
  });

  /// Rayon maximum autorisé (app_config, jamais codé en dur côté métier).
  Future<int> rayonMaximum() => _run(() async {
    final res = await _sb
        .from('app_config')
        .select('value_int')
        .eq('key', 'pro_mobile_rayon_max_km')
        .limit(1);
    return ((res as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int']
                as num?)
            ?.toInt() ??
        50;
  });

  /// Déclare (ou re-déclare) un lieu. [clientRequestId] optionnel pour
  /// l'idempotence (outbox / rejeu réseau).
  Future<void> declarerLieu({
    required String type,
    required String libelle,
    String? adresseTexte,
    String? repereLocal,
    double? latitude,
    double? longitude,
    int? rayonKm,
    String? clientRequestId,
  }) => _run(
    () => _sb.rpc(
      'pro_declarer_lieu',
      params: {
        'p_type': type,
        'p_libelle': libelle,
        'p_adresse_texte': adresseTexte,
        'p_repere_local': repereLocal,
        'p_latitude': latitude,
        'p_longitude': longitude,
        'p_rayon_deplacement_km': rayonKm,
        'p_horaires': null,
        'p_client_request_id': clientRequestId,
      },
    ),
  );

  /// Modifie SON propre lieu (le type est immuable, la vérification est
  /// annulée côté serveur).
  Future<void> modifierLieu({
    required String lieuId,
    required String libelle,
    String? adresseTexte,
    String? repereLocal,
    double? latitude,
    double? longitude,
    int? rayonKm,
  }) => _run(
    () => _sb.rpc(
      'pro_modifier_lieu',
      params: {
        'p_lieu_id': lieuId,
        'p_libelle': libelle,
        'p_adresse_texte': adresseTexte,
        'p_repere_local': repereLocal,
        'p_latitude': latitude,
        'p_longitude': longitude,
        'p_rayon_deplacement_km': rayonKm,
        'p_horaires': null,
      },
    ),
  );

  /// Supprime un de ses lieux.
  Future<void> supprimerLieu(String lieuId) =>
      _run(() => _sb.rpc('pro_supprimer_lieu', params: {'p_lieu_id': lieuId}));
}
