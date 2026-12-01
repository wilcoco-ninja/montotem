// Service MFA TOTP du poste admin (R7-F, flavor admin).
//
// La décision de sécurité reste TOUJOURS côté serveur : la porte aal2 est
// posée dans `admin_peut_partenaires()` (migration 20261108000023) et la
// ré-authentification récente est mesurée sur la claim JWT `amr`. Ce service
// ne fait que piloter l'ENRÔLEMENT et la RE-VÉRIFICATION côté client via
// l'API MFA native de supabase_flutter (gotrue) — AUCUN nouveau paquet.
//
// Codes de secours : Supabase Auth MFA n'en fournit pas nativement — HORS
// PÉRIMÈTRE V1. La procédure de réinitialisation passe par un super_admin
// (voir migration 20261108000023, section BOOTSTRAP et rapport de phase).
import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

/// Exception métier avec message FR prêt à afficher.
class AdminMfaException implements Exception {
  AdminMfaException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Facteur TOTP enrôlé : à afficher en QR (URI otpauth) + secret en repli.
class EnrolementTotp {
  const EnrolementTotp({
    required this.factorId,
    required this.uri,
    required this.secret,
  });

  final String factorId;
  final String uri;
  final String secret;
}

class AdminMfaService {
  AdminMfaService({SupabaseClient? client})
    : _sb = client ?? Supabase.instance.client;

  final SupabaseClient _sb;

  // ---------------------------------------------------------------------------
  // AAL — niveau d'assurance de la session courante
  // ---------------------------------------------------------------------------

  /// Vrai si la session courante est montée à aal2 (MFA vérifié dans cette
  /// session). En cas d'échec technique, renvoie false par prudence — le
  /// contrôle final reste côté serveur.
  Future<bool> aal2Actif() async {
    try {
      // getAuthenticatorAssuranceLevel() lit le JWT local : réponse directe,
      // pas un Future (lint await_only_futures).
      final res = _sb.auth.mfa.getAuthenticatorAssuranceLevel();
      return res.currentLevel == AuthenticatorAssuranceLevels.aal2;
    } catch (e) {
      developer.log(
        'Lecture AAL impossible',
        error: e,
        name: 'AdminMfaService',
      );
      return false;
    }
  }

  /// Vrai si l'administrateur n'a AUCUN facteur TOTP vérifié → enrôlement
  /// obligatoire à la première connexion.
  Future<bool> besoinEnrolement() async {
    try {
      final res = await _sb.auth.mfa.listFactors();
      return !res.totp.any((f) => f.status == FactorStatus.verified);
    } catch (e) {
      developer.log(
        'Liste des facteurs impossible',
        error: e,
        name: 'AdminMfaService',
      );
      // Par prudence, on demande l'écran de sécurité (il saura distinguer).
      return true;
    }
  }

  // ---------------------------------------------------------------------------
  // Enrôlement TOTP (première connexion admin)
  // ---------------------------------------------------------------------------

  /// Démarre l'enrôlement : renvoie l'URI otpauth (QR local) et le secret.
  Future<EnrolementTotp> enroller({String? friendlyName}) async {
    try {
      final res = await _sb.auth.mfa.enroll(
        factorType: FactorType.totp,
        issuer: 'MonTotem',
        friendlyName: friendlyName,
      );
      final totp = res.totp;
      if (totp == null) {
        throw AdminMfaException(
          'Enrôlement TOTP indisponible pour le moment. Réessayez.',
        );
      }
      return EnrolementTotp(
        factorId: res.id,
        uri: totp.uri,
        secret: totp.secret,
      );
    } on AdminMfaException {
      rethrow;
    } on AuthException catch (e) {
      throw AdminMfaException(_traduire(e.message));
    } catch (e) {
      developer.log('Enrôlement impossible', error: e, name: 'AdminMfaService');
      throw AdminMfaException(
        'Enrôlement impossible. Vérifiez votre connexion puis réessayez.',
      );
    }
  }

  /// Vérifie le premier code de l'application d'authentification : monte la
  /// session à aal2 en cas de succès.
  Future<void> verifierEnrolement({
    required String factorId,
    required String code,
  }) async {
    try {
      await _sb.auth.mfa.challengeAndVerify(factorId: factorId, code: code);
    } on AuthException catch (e) {
      throw AdminMfaException(_traduire(e.message));
    } catch (e) {
      developer.log(
        'Vérification enrôlement impossible',
        error: e,
        name: 'AdminMfaService',
      );
      throw AdminMfaException(
        'Vérification impossible. Vérifiez votre connexion puis réessayez.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Re-vérification (step-up) — facteur déjà vérifié, session à re-monter
  // ---------------------------------------------------------------------------

  /// Identifiant du facteur TOTP vérifié (pour la re-vérification).
  Future<String?> facteurVerifieId() async {
    try {
      final res = await _sb.auth.mfa.listFactors();
      for (final f in res.totp) {
        if (f.status == FactorStatus.verified) return f.id;
      }
      return null;
    } catch (e) {
      developer.log(
        'Liste des facteurs impossible',
        error: e,
        name: 'AdminMfaService',
      );
      return null;
    }
  }

  /// Re-vérification : nouveau défi TOTP avec le facteur vérifié.
  Future<void> reverifier(String code) async {
    final factorId = await facteurVerifieId();
    if (factorId == null) {
      throw AdminMfaException(
        'Aucun facteur TOTP actif — passez d\'abord par l\'enrôlement.',
      );
    }
    try {
      await _sb.auth.mfa.challengeAndVerify(factorId: factorId, code: code);
    } on AuthException catch (e) {
      throw AdminMfaException(_traduire(e.message));
    } catch (e) {
      developer.log(
        'Re-vérification impossible',
        error: e,
        name: 'AdminMfaService',
      );
      throw AdminMfaException(
        'Vérification impossible. Vérifiez votre connexion puis réessayez.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Messages d'erreur : génériques en FR, sans détail technique
  // ---------------------------------------------------------------------------
  String _traduire(String brut) {
    final m = brut.toLowerCase();
    if (m.contains('invalid') || m.contains('expired') || m.contains('token')) {
      return 'Code invalide ou expiré — saisissez le code actuel de votre application d\'authentification.';
    }
    if (m.contains('enroll') || m.contains('factor')) {
      return 'Enrôlement TOTP indisponible pour le moment. Réessayez.';
    }
    return 'Une erreur de sécurité est survenue. Réessayez.';
  }
}
