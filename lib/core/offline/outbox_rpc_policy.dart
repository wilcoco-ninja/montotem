enum OutboxRpcErrorDisposition {
  alreadyApplied,
  businessRefusal,
  session,
  signature,
  preserve,
}

class OutboxRpcFailure implements Exception {
  const OutboxRpcFailure({
    required this.rpc,
    required this.code,
    required this.message,
  });

  final String rpc;
  final String? code;
  final String message;

  @override
  String toString() => 'OutboxRpcFailure($rpc, $code): $message';
}

const Map<String, Map<String, List<String>>> _businessMessages = {
  'create_ride': {
    'P0001': ['COURSE_EN_COURS'],
    '22023': [
      'SERVICE_INVALIDE',
      'PAIEMENT_INVALIDE',
      'POSITION_INVALIDE',
      'TARIF_NON_CONFIGURE',
    ],
  },
  'ride_action': {
    'P0001': [
      'STATUT_INVALIDE',
      'PRESTATAIRE_NON_ACTIF',
      'SERVICE_INCOMPATIBLE',
      'MOMO_NON_CONFIGURE',
      'POSITION_INCONNUE',
      'TROP_LOIN',
    ],
    'P0002': ['INTROUVABLE'],
    '22023': ['TARIF_INVALIDE', 'ACTION_INVALIDE'],
    '42501': ['INTERDIT'],
  },
  'ride_confirm_otp': {
    'P0001': ['STATUT_INVALIDE', 'OTP_INVALIDE', 'OTP_EXPIRE', 'OTP_EPUISE'],
    'P0002': ['OTP_INTROUVABLE'],
    '22023': ['OTP_INVALIDE'],
    '42501': ['INTERDIT'],
  },
  'submit_ride_review': {
    'P0001': ['STATUT_INVALIDE'],
    'P0002': ['INTROUVABLE'],
    '22023': ['NOTE_INVALIDE', 'COMMENT_TROP_LONG'],
  },
  'create_mission': {
    'P0001': [
      'COMPTE_SUSPENDU',
      'POSITION_INCONNUE',
      'PRESTATAIRE_INDISPONIBLE',
      'WALLET_BLOQUE',
      'VEHICULE_NON_PRIS_EN_CHARGE',
      'PAIEMENT_MOBILE_INDISPONIBLE',
      'TROP_DE_DEMANDES',
      'HORS_RAYON',
    ],
    'P0002': ['PRESTATAIRE_INTROUVABLE', 'PRESTATION_INTROUVABLE'],
    '22023': ['VEHICULE_INVALIDE', 'PRESTATIONS_OBLIGATOIRES'],
  },
  'mission_provider_action': {
    'P0001': [
      'STATUT_INVALIDE',
      'PRESTATAIRE_NON_VALIDE',
      'FRAIS_NON_PAYES',
      'POSITION_INCONNUE',
      'TROP_LOIN',
    ],
    'P0002': ['INTROUVABLE'],
    '22023': ['ACTION_INVALIDE'],
  },
  'cancel_mission': {
    'P0001': ['STATUT_INVALIDE'],
    'P0002': ['INTROUVABLE'],
  },
  'send_mission_message': {
    'P0001': ['STATUT_INVALIDE'],
    'P0002': ['INTROUVABLE'],
    '22023': ['MESSAGE_VIDE'],
  },
  'submit_review': {
    'P0001': ['STATUT_INVALIDE'],
    'P0002': ['INTROUVABLE'],
    '22023': ['NOTE_INVALIDE'],
  },
  'pro_enregistrer_document': {
    'P0001': [
      'fonctionnalité documents pro est actuellement désactivée',
      'Réservé aux prestataires',
      'Chemin invalide',
      'Type de justificatif inconnu',
      'Type de fichier non autorisé',
      'Fichier trop grand',
      'Nombre maximal de documents atteint',
    ],
  },
  'pro_definir_stock_piece': {
    'P0001': [
      'profil étendu est actuellement désactivée',
      'Compte suspendu',
      'État de pièce invalide',
      'Quantité invalide',
      'Pièce inconnue ou désactivée',
    ],
  },
  'pro_utiliser_piece_intervention': {
    'P0001': [
      'profil étendu est actuellement désactivée',
      'Compte suspendu',
      'Identifiant de requête trop long',
      'État de pièce invalide',
      'Quantité invalide',
      'Pièce inconnue ou désactivée',
      'Mission inconnue pour ce prestataire',
      'La mission n\'est pas en cours',
      'Stock insuffisant',
    ],
  },
  'pro_soumettre_dossier': {
    'P0001': [
      'onboarding est actuellement',
      'Identifiant de requête trop long',
      'Aucun dossier d\'inscription trouvé',
      'Confirmez d\'abord votre contact',
      'Compte suspendu',
      'Votre dossier a été refusé',
      'Un de vos documents est expiré',
      'Dossier incomplet',
    ],
  },
};

OutboxRpcErrorDisposition classifyOutboxRpcError({
  required String rpc,
  required String? code,
  required String message,
}) {
  final normalizedCode = (code ?? '').toUpperCase();
  final normalizedMessage = message.toLowerCase();

  if (normalizedCode == '28000' ||
      normalizedCode == 'PGRST301' ||
      normalizedCode == 'PGRST302' ||
      normalizedCode == 'PGRST303' ||
      (normalizedCode == 'P0001' &&
          rpc.startsWith('pro_') &&
          normalizedMessage.contains('non connecté'))) {
    return OutboxRpcErrorDisposition.session;
  }
  if (normalizedCode == 'PGRST202' || normalizedCode == 'PGRST203') {
    return OutboxRpcErrorDisposition.signature;
  }

  if (_isAlreadyApplied(rpc, normalizedCode, normalizedMessage)) {
    return OutboxRpcErrorDisposition.alreadyApplied;
  }

  final messages = _businessMessages[rpc]?[normalizedCode];
  if (messages != null &&
      messages.any(
        (candidate) => normalizedMessage.contains(candidate.toLowerCase()),
      )) {
    return OutboxRpcErrorDisposition.businessRefusal;
  }
  return OutboxRpcErrorDisposition.preserve;
}

bool _isAlreadyApplied(String rpc, String code, String message) {
  if ((rpc == 'submit_review' || rpc == 'submit_ride_review') &&
      code == 'P0001' &&
      message.contains('avis_deja_donne')) {
    return true;
  }
  if (code != '23505' || !message.contains('client_request_id')) return false;
  return rpc == 'pro_enregistrer_document' ||
      rpc == 'pro_utiliser_piece_intervention' ||
      rpc == 'pro_soumettre_dossier';
}

bool outboxRpcErrorMayHaveCommitted(OutboxRpcFailure failure) {
  final code = failure.code?.toUpperCase() ?? '';
  if (code.startsWith('08')) return true;
  if (code.startsWith('40') || code.startsWith('53')) return false;
  if (code == 'PGRST000' ||
      code == 'PGRST001' ||
      code == 'PGRST002' ||
      code == 'PGRST003' ||
      code == 'PGRST202' ||
      code == 'PGRST203' ||
      code == '28000' ||
      code == 'PGRST301' ||
      code == 'PGRST302' ||
      code == 'PGRST303') {
    return false;
  }
  return true;
}
