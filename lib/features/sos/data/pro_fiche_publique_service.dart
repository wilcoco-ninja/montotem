import 'package:supabase_flutter/supabase_flutter.dart';

/// Fiche publique d'un prestataire côté CLIENT (phase R6, point F —
/// affichage uniquement, derrière le flag serveur
/// `pro.lieux_outillage.enabled` de la RPC `pro_fiche_publique`).
///
/// La RPC (migration 20261108000013) ne renvoie JAMAIS de document, de
/// chemin de fichier, de numéro d'identité, de téléphone, de stock ni
/// d'outillage :
/// - lieu fixe  : repère local + position ARRONDIE (jamais l'adresse exacte
///   avant qu'une commande ne soit acceptée) ;
/// - pro mobile : rayon de déplacement uniquement, JAMAIS de coordonnées ni
///   de position en temps réel.
///
/// Tout échec (flag désactivé, prestataire inconnu ou suspendu) renvoie
/// `null` : la section s'efface silencieusement, le parcours client n'est
/// JAMAIS bloqué par la fiche.
class ProFichePubliqueException implements Exception {
  const ProFichePubliqueException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ProFichePubliqueService {
  ProFichePubliqueService({this._client});

  final SupabaseClient? _client;

  SupabaseClient get _sb => _client ?? Supabase.instance.client;

  /// Charge la fiche publique d'un prestataire (null si rien à afficher).
  Future<ProFichePublique?> charger(String providerId) async {
    if (providerId.isEmpty) return null;
    try {
      final data = await _sb.rpc(
        'pro_fiche_publique',
        params: {'p_provider_id': providerId},
      );
      if (data is! Map) return null;
      return ProFichePublique.fromJson(Map<String, dynamic>.from(data));
    } catch (error) {
      throw ProFichePubliqueException(
        error is Exception
            ? 'Impossible de charger les lieux et métiers. Vérifiez votre connexion.'
            : 'Impossible de charger les lieux et métiers.',
      );
    }
  }
}

/// Fiche publique lisible par le client.
class ProFichePublique {
  const ProFichePublique({
    required this.providerId,
    required this.metiers,
    required this.interventionsReussies,
    required this.lieux,
  });

  factory ProFichePublique.fromJson(Map<String, dynamic> j) {
    final metiers =
        (j['metiers'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];
    final lieux =
        (j['lieux'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];
    return ProFichePublique(
      providerId: (j['provider_id'] as String?) ?? '',
      metiers: metiers
          .map(ProFicheMetier.fromJson)
          .where((m) => m.verifie)
          .toList(growable: false),
      interventionsReussies:
          (j['interventions_reussies'] as num?)?.toInt() ?? 0,
      lieux: lieux.map(ProFicheLieu.fromJson).toList(growable: false),
    );
  }

  final String providerId;

  /// Métiers VALIDÉS uniquement (les déclarés ne sont jamais présentés
  /// comme vérifiés — règle R4/R6).
  final List<ProFicheMetier> metiers;

  final int interventionsReussies;
  final List<ProFicheLieu> lieux;

  /// « Se déplace chez vous » / « Atelier à [repère local] » — une ligne par
  /// type de lieu (un pro peut avoir les deux ; les deux façons se valent).
  List<String> get lignesLieu {
    final out = <String>[];
    for (final l in lieux) {
      if (l.estMobile) {
        final rayon = l.rayonKm;
        out.add(
          rayon == null
              ? 'Se déplace chez vous'
              : 'Se déplace chez vous (jusqu\'à '
                    '${rayon.toStringAsFixed(0)} km)',
        );
      } else if (l.repereLocal != null && l.repereLocal!.isNotEmpty) {
        out.add('Atelier à ${l.repereLocal}');
      }
    }
    return out;
  }
}

/// Un métier de la fiche (validé uniquement).
class ProFicheMetier {
  const ProFicheMetier({
    required this.code,
    required this.libelle,
    required this.verifie,
    this.niveau,
  });

  factory ProFicheMetier.fromJson(Map<String, dynamic> j) => ProFicheMetier(
    code: (j['code'] as String?) ?? '',
    libelle: (j['libelle'] as String?) ?? ((j['code'] as String?) ?? ''),
    verifie: j['verifie'] == true,
    niveau: (j['niveau'] as num?)?.toInt(),
  );

  final String code;
  final String libelle;
  final bool verifie;
  final int? niveau;
}

/// Un lieu de travail PUBLIÉ (position approximative au plus ; jamais
/// d'adresse exacte, jamais de position temps réel).
class ProFicheLieu {
  const ProFicheLieu({
    required this.type,
    required this.statut,
    required this.verifie,
    this.libelle,
    this.repereLocal,
    this.rayonKm,
  });

  factory ProFicheLieu.fromJson(Map<String, dynamic> j) => ProFicheLieu(
    type: (j['type'] as String?) ?? 'fixe',
    statut: (j['statut'] as String?) ?? 'declare',
    verifie: j['verifie'] == true,
    libelle: j['libelle'] as String?,
    repereLocal: j['repere_local'] as String?,
    rayonKm: (j['rayon_deplacement_km'] as num?)?.toDouble(),
  );

  /// 'fixe' | 'mobile'
  final String type;
  final String statut;
  final bool verifie;

  final String? libelle;
  final String? repereLocal;
  final double? rayonKm;

  bool get estMobile => type == 'mobile';
}
