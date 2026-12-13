// Persistance de la session Supabase dans le stockage chiffre de l'appareil.
//
// Par defaut, supabase_flutter enregistre le jeton de session dans
// SharedPreferences (non chiffre). Cette implementation remplace ce
// comportement par flutter_secure_storage (Keychain iOS / Keystore Android).
//
// Branche : Supabase.initialize > authOptions > FlutterAuthClientOptions
//           > localStorage: SessionSecuriseeLecture()

import 'dart:developer' as developer;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Coffre partagé pour les secrets persistés avec Keychain/Keystore.
class StockageSecurise {
  StockageSecurise._();

  static const FlutterSecureStorage _stockage = FlutterSecureStorage();

  static Future<bool> contient(String cle) => _stockage.containsKey(key: cle);

  static Future<String?> lire(String cle) => _stockage.read(key: cle);

  static Future<void> ecrire(String cle, String valeur) =>
      _stockage.write(key: cle, value: valeur);

  static Future<void> supprimer(String cle) => _stockage.delete(key: cle);
}

/// Stockage de session chiffre pour supabase_flutter.
class SessionSecuriseeLecture extends LocalStorage {
  const SessionSecuriseeLecture();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async {
    try {
      return await StockageSecurise.contient(supabasePersistSessionKey);
    } catch (e) {
      developer.log(
        'Lecture du stockage securise impossible',
        error: e,
        name: 'SessionSecuriseeLecture',
      );
      return false;
    }
  }

  @override
  Future<String?> accessToken() async {
    try {
      return await StockageSecurise.lire(supabasePersistSessionKey);
    } catch (e) {
      developer.log(
        'Lecture du stockage securise impossible',
        error: e,
        name: 'SessionSecuriseeLecture',
      );
      return null;
    }
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      await StockageSecurise.ecrire(
        supabasePersistSessionKey,
        persistSessionString,
      );
    } catch (e) {
      developer.log(
        'Ecriture du stockage securise impossible',
        error: e,
        name: 'SessionSecuriseeLecture',
      );
    }
  }

  @override
  Future<void> removePersistedSession() async {
    try {
      await StockageSecurise.supprimer(supabasePersistSessionKey);
    } catch (e) {
      developer.log(
        'Suppression du stockage securise impossible',
        error: e,
        name: 'SessionSecuriseeLecture',
      );
    }
  }
}
