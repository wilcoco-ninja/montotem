import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/offline/outbox_service.dart';

/// Données « Mon stock de pièces » (phase R6, points B + C + E) — stock
/// STRICTEMENT PRIVÉ du prestataire.
///
/// Écritures UNIQUEMENT via les RPC sécurisées des migrations
/// 20261108000014/15/16 (flag serveur `pro.profil_etendu.enabled`, garde
/// `pro_profil_etendu_garde`, journal immuable, audit). Le serveur reste la
/// seule autorité : jamais de stock négatif, jamais de ligne d'étagère
/// retirée avant zéro.
///
/// PRIVÉ : ce stock n'est JAMAIS affiché aux clients, ni dans pro_badges,
/// pro_compatible_panne, le matching ou la fiche publique. Seules les
/// PIÈCES UTILISÉES sur une mission (lignes de facture
/// `mission_pieces_facture`, état neuf/occasion + quantité) sont visibles
/// du client — jamais l'étagère ni les quantités en stock.
///
/// Hors-ligne : lieu, stock et utilisation de pièce passent par l'outbox
/// idempotente existante ([OutboxService]) ; un refus serveur définitif
/// (stock insuffisant…) retire la tâche et le pro est informé clairement.
class ProStockException implements Exception {
  const ProStockException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Échec réseau (hors-ligne, coupure) : DISTINCT d'un refus métier —
/// dans l'outbox, une erreur réseau conserve la tâche, un refus définitif
/// la retire (contrat OutboxService).
class ProStockReseauException extends ProStockException {
  const ProStockReseauException(super.message);
}

/// Une pièce du référentiel MonTotem (liste de pièces existante, migration
/// 20261108000002) — lecture `authenticated`, jamais modifiée par le pro
/// (hors proposition).
class PieceReferentiel {
  const PieceReferentiel({
    required this.code,
    required this.libelle,
    this.familleCode,
    this.familleLibelle,
  });

  factory PieceReferentiel.fromJson(Map<String, dynamic> j) => PieceReferentiel(
    code: j['code'] as String,
    libelle: (j['libelle'] as String?) ?? (j['code'] as String),
    familleCode: j['famille_code'] as String?,
    familleLibelle: j['famille_libelle'] as String?,
  );

  final String code;
  final String libelle;
  final String? familleCode;
  final String? familleLibelle;

  /// Famille affichée (libellé si connu, sinon code, sinon « Autres »).
  String get libelleFamille {
    if (familleLibelle != null && familleLibelle!.isNotEmpty) {
      return familleLibelle!;
    }
    if (familleCode != null && familleCode!.isNotEmpty) return familleCode!;
    return 'Autres pièces';
  }
}

/// Une ligne de l'étagère PRIVÉE : pièce × état (neuf / occasion), quantité.
class LigneStock {
  const LigneStock({
    required this.pieceCode,
    required this.etat,
    required this.quantite,
  });

  factory LigneStock.fromJson(Map<String, dynamic> j) => LigneStock(
    pieceCode: j['piece_code'] as String,
    etat: (j['etat'] as String?) ?? 'neuf',
    quantite: (j['quantite'] as num?)?.toInt() ?? 0,
  );

  final String pieceCode;

  /// 'neuf' | 'occasion'
  final String etat;
  final int quantite;
}

/// État complet de l'écran « Mon stock de pièces ».
class ProStockEtat {
  const ProStockEtat({
    required this.active,
    required this.catalogue,
    required this.lignes,
  });

  final bool active;

  /// Liste de pièces MonTotel (référentiel existant), triée par famille.
  final List<PieceReferentiel> catalogue;

  /// Mes lignes d'étagère (privées).
  final List<LigneStock> lignes;

  static const ProStockEtat vide = ProStockEtat(
    active: false,
    catalogue: [],
    lignes: [],
  );

  /// Quantité en stock pour une pièce dans un état donné (0 si absente).
  int quantite(String pieceCode, String etat) {
    for (final l in lignes) {
      if (l.pieceCode == pieceCode && l.etat == etat) return l.quantite;
    }
    return 0;
  }
}

/// Une ligne de facture « pièce » d'une mission (état neuf/occasion +
/// quantité). Source de la section facture, côté prestataire ET client.
class LigneFactureMission {
  const LigneFactureMission({
    required this.pieceCode,
    required this.libelle,
    required this.etat,
    required this.quantite,
    required this.annule,
  });

  factory LigneFactureMission.fromJson(Map<String, dynamic> j) =>
      LigneFactureMission(
        pieceCode: (j['piece_code'] as String?) ?? '',
        libelle:
            (j['libelle'] as String?) ?? ((j['piece_code'] as String?) ?? ''),
        etat: (j['etat'] as String?) ?? 'neuf',
        quantite: (j['quantite'] as num?)?.toInt() ?? 0,
        annule: j['annule_le'] != null,
      );

  final String pieceCode;
  final String libelle;

  /// 'neuf' | 'occasion'
  final String etat;
  final int quantite;
  final bool annule;

  String get libelleEtat => etat == 'occasion' ? 'Occasion' : 'Neuf';
}

/// Résultat d'une écriture de stock.
class ResultatEcriture {
  const ResultatEcriture._(this.envoye, this.horsLigne, this.message);

  final bool envoye;
  final bool horsLigne;
  final String message;

  static const ResultatEcriture ok = ResultatEcriture._(
    true,
    false,
    'Stock mis à jour.',
  );

  /// Hors-ligne : la demande est dans l'outbox, elle partira au retour du
  /// réseau. Le pro est prévenu que le compteur affiché peut diffuser avec
  /// un léger retard.
  static const ResultatEcriture file = ResultatEcriture._(
    true,
    true,
    'Réseau absent : modification enregistrée sur le téléphone, elle partira '
    'automatiquement dès le retour du réseau.',
  );

  factory ResultatEcriture.echec(String message) =>
      ResultatEcriture._(false, false, message);

  /// Succès avec un message personnalisé (service + tests injectés).
  static ResultatEcriture succes(String message) =>
      ResultatEcriture._(true, false, message);
}

class ProStockService {
  ProStockService({
    String? Function()? uidProvider,
    Future<bool> Function()? reseauIndisponibleProvider,
  }) : _uidProvider = uidProvider ?? _supabaseUid,
       _reseauIndisponible =
           reseauIndisponibleProvider ?? OutboxService.reseauIndisponible;

  static String? _supabaseUid() =>
      Supabase.instance.client.auth.currentUser?.id;

  final String? Function() _uidProvider;
  final Future<bool> Function() _reseauIndisponible;

  SupabaseClient get _sb => Supabase.instance.client;

  String? get currentUserId => _uidProvider();

  Future<T> _run<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      throw ProStockException(_message(e.message));
    } on ProStockException {
      rethrow;
    } catch (e) {
      developer.log('Erreur pro stock', error: e, name: 'ProStock');
      throw const ProStockReseauException(
        'Connexion impossible. Vérifiez votre réseau et réessayez.',
      );
    }
  }

  /// Traduit les erreurs SQL en messages français clairs (messages serveur
  /// des migrations 13/14/15/16 — jamais réinventés côté client).
  String _message(String m) {
    if (m.contains('profil étendu est actuellement désactivée')) {
      return 'La fonctionnalité profil étendu est actuellement désactivée.';
    }
    if (m.contains('Compte suspendu')) {
      return 'Votre compte est suspendu : contactez notre équipe.';
    }
    if (m.contains('Stock insuffisant')) {
      return 'Stock insuffisant : la quantité demandée dépasse votre étagère.';
    }
    if (m.contains('Retirez d\'abord le stock')) {
      return 'Cette pièce est encore en stock : mettez sa quantité à 0 '
          'avant de la retirer de l\'étagère.';
    }
    if (m.contains('Pièce inconnue dans votre stock')) {
      return 'Pièce inconnue dans votre stock.';
    }
    if (m.contains('Pièce inconnue ou désactivée')) {
      return 'Pièce inconnue ou désactivée : proposez-la via le référentiel.';
    }
    if (m.contains('La mission n\'est pas en cours')) {
      return 'Cette mission n\'est plus en cours : la pièce ne peut plus '
          'être utilisée.';
    }
    if (m.contains('Mission inconnue')) {
      return 'Mission inconnue pour vous.';
    }
    if (m.contains('Aucune utilisation à annuler')) {
      return 'Aucune utilisation à annuler pour cette pièce.';
    }
    if (m.contains('clôturée')) {
      return 'La facture est clôturée : l\'utilisation ne peut plus être '
          'annulée.';
    }
    if (m.contains('État de pièce invalide')) {
      return 'État de pièce invalide (neuf ou occasion).';
    }
    if (m.contains('Quantité invalide')) {
      return 'Quantité invalide.';
    }
    if (m.contains('Motif invalide')) {
      return 'Motif invalide.';
    }
    if (m.contains('trop long')) {
      return 'Identifiant de requête trop long.';
    }
    if (m.contains('Non connecté')) {
      return 'Session expirée. Reconnectez-vous.';
    }
    if (m.contains('Réservé aux prestataires')) {
      return 'Réservé aux prestataires.';
    }
    return 'Opération refusée : $m';
  }

  // ---------------------------------------------------------------------------
  // Lecture
  // ---------------------------------------------------------------------------

  /// Charge tout l'état de l'écran « Mon stock de pièces » en un passage :
  /// flag, catalogue (référentiel + familles) et étagère privée.
  Future<ProStockEtat> chargerEtat() => _run(() async {
    final uid = currentUserId;
    if (uid == null) {
      throw const ProStockException('Session expirée. Reconnectez-vous.');
    }

    final res = await Future.wait([
      // 0 : flag (affichage uniquement — le serveur reste l'autorité).
      _sb
          .from('app_config')
          .select('value_int')
          .eq('key', 'pro.profil_etendu.enabled')
          .limit(1),
      // 1 : référentiel pièces actif (liste de pièces MonTotem EXISTANTE).
      _sb
          .from('piece')
          .select('code, libelle, famille_code')
          .eq('actif', true)
          .order('libelle'),
      // 2 : familles (pour les libellés de filtre).
      _sb.from('piece_famille').select('code, libelle'),
      // 3 : MON étagère (RLS : propriétaire uniquement).
      _sb
          .from('pro_stock_piece')
          .select('piece_code, etat, quantite')
          .eq('provider_id', uid),
    ]);

    final active =
        ((res[0] as List)
                    .whereType<Map<String, dynamic>>()
                    .firstOrNull?['value_int']
                as num?)
            ?.toInt() ==
        1;

    final familles = <String, String>{
      for (final f in (res[2] as List).whereType<Map<String, dynamic>>())
        f['code'] as String: (f['libelle'] as String?) ?? '',
    };

    final catalogue = (res[1] as List)
        .whereType<Map<String, dynamic>>()
        .map((r) => Map<String, dynamic>.from(r))
        .map(
          (r) => PieceReferentiel.fromJson({
            ...r,
            'famille_libelle': familles[r['famille_code']],
          }),
        )
        .toList(growable: false);

    final lignes = (res[3] as List)
        .whereType<Map<String, dynamic>>()
        .map((r) => Map<String, dynamic>.from(r))
        .map(LigneStock.fromJson)
        .toList(growable: false);

    return ProStockEtat(active: active, catalogue: catalogue, lignes: lignes);
  });

  /// Lignes de facture « pièces » d'une mission (RPC `mission_pieces_facture`,
  /// migration 20261108000016) : JAMAIS le stock, JAMAIS de prix tant que la
  /// règle de tarification n'est pas décidée. Lisible par le prestataire ET le
  /// client de la mission (le panneau client réutilise la même source).
  Future<List<LigneFactureMission>> lignesFactureMission(String missionId) =>
      _run(() async {
        final rows = await _sb.rpc(
          'mission_pieces_facture',
          params: {'p_mission_id': missionId},
        );
        return (rows as List)
            .whereType<Map<String, dynamic>>()
            .map((r) => Map<String, dynamic>.from(r))
            .map(LigneFactureMission.fromJson)
            .toList(growable: false);
      });

  // ---------------------------------------------------------------------------
  // Écritures (RPC du point C — le serveur vérifie tout, y compris le flag)
  // ---------------------------------------------------------------------------

  /// Fixe la quantité ABSOLUE en étagère (mouvement 'ajustement' du delta).
  /// Hors-ligne : passage par l'outbox (kind [kindOutboxStock]).
  Future<ResultatEcriture> definirStock(
    String pieceCode,
    String etat,
    int quantite,
  ) async {
    final uid = currentUserId;
    if (uid == null) {
      return const ResultatEcriture.echec('Session expirée. Reconnectez-vous.');
    }
    final reference = OutboxService.nouvelleReference('prostock');
    try {
      await _run(
        () => _sb.rpc(
          'pro_definir_stock_piece',
          params: {
            'p_piece_code': pieceCode,
            'p_etat': etat,
            'p_quantite': quantite,
          },
        ),
      );
      return ResultatEcriture.ok;
    } on ProStockReseauException {
      final reseauAbsent = await _reseauIndisponible();
      if (!reseauAbsent) {
        return const ResultatEcriture.echec(
          'Modification impossible pour le moment. Réessayez dans un instant.',
        );
      }
      await OutboxService.instance.enregistrer(
        kind: kindOutboxStock,
        clientRequestId: reference,
        payload: {
          'action': 'definir',
          'piece_code': pieceCode,
          'etat': etat,
          'quantite': quantite,
          'req': reference,
        },
      );
      return ResultatEcriture.file;
    } on ProStockException catch (e) {
      return ResultatEcriture.echec(e.message);
    }
  }

  /// Retire une ligne d'étagère VIDE (quantité 0) — le journal reste.
  Future<ResultatEcriture> retirerStock(String pieceCode, String etat) =>
      _run(() async {
        await _sb.rpc(
          'pro_retirer_stock_piece',
          params: {'p_piece_code': pieceCode, 'p_etat': etat},
        );
        return ResultatEcriture.ok;
      });

  /// Utilise une pièce du stock sur une mission EN COURS (décrément verrouillé
  /// + mouvement + ligne de facture en une transaction serveur). La quantité
  /// est plafonnée au stock par le serveur (jamais de stock négatif).
  /// Idempotent par [clientRequestId] : un rejeu ne décrémente pas deux fois.
  Future<ResultatEcriture> utiliserPiece(
    String missionId,
    String pieceCode,
    String etat,
    int quantite, {
    String? clientRequestId,
  }) async {
    final uid = currentUserId;
    if (uid == null) {
      return const ResultatEcriture.echec('Session expirée. Reconnectez-vous.');
    }
    final reference =
        clientRequestId ?? OutboxService.nouvelleReference('proutil');
    try {
      await _run(
        () => _sb.rpc(
          'pro_utiliser_piece_intervention',
          params: {
            'p_mission_id': missionId,
            'p_piece_code': pieceCode,
            'p_etat': etat,
            'p_quantite': quantite,
            'p_client_request_id': reference,
          },
        ),
      );
      return const ResultatEcriture._(
        true,
        false,
        'Pièce utilisée : elle apparaîtra sur la facture de la mission.',
      );
    } on ProStockReseauException {
      final reseauAbsent = await _reseauIndisponible();
      if (!reseauAbsent) {
        return const ResultatEcriture.echec(
          'Utilisation impossible pour le moment. Réessayez dans un instant.',
        );
      }
      await OutboxService.instance.enregistrer(
        kind: kindOutboxUtilisation,
        clientRequestId: reference,
        payload: {
          'mission_id': missionId,
          'piece_code': pieceCode,
          'etat': etat,
          'quantite': quantite,
          'req': reference,
        },
      );
      return ResultatEcriture.file;
    } on ProStockException catch (e) {
      // Refus serveur définitif (ex. stock insuffisant) : informé clairement,
      // JAMAIS mis en file.
      return ResultatEcriture.echec(e.message);
    }
  }

  /// Annule une utilisation AVANT la clôture de la facture : la pièce retourne
  /// en stock (mouvement 'correction'), la ligne de facture est marquée
  /// annulée.
  Future<ResultatEcriture> annulerUtilisation(
    String missionId,
    String pieceCode,
    String etat,
  ) => _run(() async {
    await _sb.rpc(
      'pro_annuler_utilisation_piece',
      params: {
        'p_mission_id': missionId,
        'p_piece_code': pieceCode,
        'p_etat': etat,
      },
    );
    return const ResultatEcriture._(
      true,
      false,
      'Utilisation annulée : la pièce est retournée dans votre stock.',
    );
  });

  // ---------------------------------------------------------------------------
  // Outbox (handlers enregistrés au démarrage, cf. main.dart)
  // ---------------------------------------------------------------------------

  /// Kind outbox « étagère » (définir / retirer).
  static const String kindOutboxStock = 'pro_stock';

  /// Kind outbox « utilisation de pièce » (mission en cours).
  static const String kindOutboxUtilisation = 'pro_stock_utilisation';

  /// Handler outbox : rejoue une DÉFINITION de quantité.
  /// Contrat OutboxService : true = consommée, false = refus définitif
  /// (retirée, le pro sera informé au prochain écran), exception = échec
  /// transitoire (conserver, réessayer).
  static Future<bool> rejouerStock(Map<String, dynamic> payload) async {
    final action = payload['action'] as String?;
    final pieceCode = payload['piece_code'] as String?;
    final etat = payload['etat'] as String?;
    final reference = payload['req'] as String?;
    if (action != 'definir' || pieceCode == null || etat == null) {
      return false; // payload inexploitable : on la retire.
    }
    final quantite = (payload['quantite'] as num?)?.toInt();
    if (quantite == null) return false;

    final service = ProStockService();
    try {
      await service._run(
        () => service._sb.rpc(
          'pro_definir_stock_piece',
          params: {
            'p_piece_code': pieceCode,
            'p_etat': etat,
            'p_quantite': quantite,
          },
        ),
      );
      return true;
    } on ProStockReseauException {
      rethrow; // coupure : conservée, réessai avec délai.
    } on ProStockException catch (e) {
      // Refus définitif (pièce désactivée, suspendu…) : retirée.
      developer.log('Stock refusé au rejeu', error: e, name: 'ProStock');
      return false;
    }
  }

  /// Handler outbox : rejoue une UTILISATION de pièce (idempotent par
  /// référence — le serveur ne décrémente jamais deux fois).
  static Future<bool> rejouerUtilisation(Map<String, dynamic> payload) async {
    final missionId = payload['mission_id'] as String?;
    final pieceCode = payload['piece_code'] as String?;
    final etat = payload['etat'] as String?;
    final quantite = (payload['quantite'] as num?)?.toInt();
    final reference = payload['req'] as String?;
    if (missionId == null ||
        pieceCode == null ||
        etat == null ||
        quantite == null ||
        reference == null) {
      return false;
    }

    final service = ProStockService();
    try {
      await service._run(
        () => service._sb.rpc(
          'pro_utiliser_piece_intervention',
          params: {
            'p_mission_id': missionId,
            'p_piece_code': pieceCode,
            'p_etat': etat,
            'p_quantite': quantite,
            'p_client_request_id': reference,
          },
        ),
      );
      return true;
    } on ProStockReseauException {
      rethrow;
    } on ProStockException catch (e) {
      // Refus définitif — typiquement STOCK INSUFFISANT au retour du réseau :
      // la tâche est retirée et le pro est informé clairement (le message
      // serveur est conservé dans le log pour l'écran).
      developer.log(
        'Utilisation refusée au rejeu : ${e.message}',
        error: e,
        name: 'ProStock',
      );
      return false;
    }
  }
}
