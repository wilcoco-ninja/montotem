import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:montotem/core/storage/hive_securisee.dart';

/// Cache local clé/valeur (Hive) pour le mode hors ligne.
/// Ne contient que des données de l'utilisateur connecté : il est vidé à la
/// déconnexion. Les erreurs des opérations de cache ordinaires sont journalisées;
/// les erreurs d'effacement sont remontées pour ne pas masquer une déconnexion
/// incomplète.
class LocalCache {
  LocalCache._();

  static final LocalCache instance = LocalCache._();

  static const String _nomBoite = 'montotem_cache';

  Box<String>? _boite;

  bool get pret => _boite != null && _boite!.isOpen;

  Future<void> init() async {
    if (pret) return;
    await Hive.initFlutter();
    final chiffrement = await HiveSecurisee.instance.obtenirChiffrement();
    if (chiffrement == null) {
      throw StateError('Chiffrement Hive local indisponible');
    }
    try {
      _boite = await Hive.openBox<String>(
        _nomBoite,
        encryptionCipher: chiffrement,
      );
    } catch (e, stackTrace) {
      developer.log(
        'Ouverture du cache chiffré impossible; réinitialisation de la boîte',
        error: e,
        stackTrace: stackTrace,
        name: 'LocalCache',
      );
      await Hive.deleteBoxFromDisk(_nomBoite);
      _boite = await Hive.openBox<String>(
        _nomBoite,
        encryptionCipher: chiffrement,
      );
    }
  }

  /// Initialisation pour tests unitaires uniquement (repertoire temporaire) :
  /// meme boite, meme API que [init], sans le chemin d'application Flutter.
  @visibleForTesting
  Future<void> initPourTests(String chemin) async {
    if (pret) return;
    Hive.init(chemin);
    _boite = await Hive.openBox<String>(
      _nomBoite,
      encryptionCipher: HiveSecurisee.chiffrementPourTests(),
    );
  }

  String? lire(String cle) {
    try {
      return pret ? _boite!.get(cle) : null;
    } catch (e) {
      developer.log('Lecture cache $cle', error: e, name: 'LocalCache');
      return null;
    }
  }

  Future<void> ecrire(String cle, String valeur) async {
    try {
      if (pret) await _boite!.put(cle, valeur);
    } catch (e) {
      developer.log('Écriture cache $cle', error: e, name: 'LocalCache');
    }
  }

  Future<void> supprimer(String cle) async {
    try {
      if (pret) await _boite!.delete(cle);
    } catch (e) {
      developer.log('Suppression cache $cle', error: e, name: 'LocalCache');
    }
  }

  /// À appeler à la déconnexion : aucune donnée d'un compte ne doit rester
  /// lisible par le suivant sur le même téléphone.
  Future<void> clearUserData() async {
    try {
      if (!pret) await init();
      final boite = _boite;
      if (boite == null || !boite.isOpen) {
        throw StateError('La boîte du cache local n’est pas ouverte');
      }
      await boite.clear();
    } catch (e, stackTrace) {
      developer.log(
        'Vidage du cache utilisateur échoué',
        error: e,
        stackTrace: stackTrace,
        name: 'LocalCache',
      );
      rethrow;
    }
  }

  Future<void> effacerDonneesUtilisateur() => clearUserData();

  @visibleForTesting
  Future<void> fermer() async {
    final boite = _boite;
    if (boite != null && boite.isOpen) await boite.close();
    _boite = null;
  }
}
