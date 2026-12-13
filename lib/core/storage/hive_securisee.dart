import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:math';
import 'dart:typed_data';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:montotem/core/storage/session_securisee.dart';

/// Gestionnaire unique de la clé AES utilisée pour les boîtes Hive sensibles.
class HiveSecurisee {
  HiveSecurisee._();

  static final HiveSecurisee instance = HiveSecurisee._();

  static const String _cleStockee = 'montotem_hive_aes_key';
  static HiveAesCipher? _chiffrementDeTest;

  HiveAesCipher? _chiffrement;
  Future<HiveAesCipher?>? _chargementEnCours;

  Future<HiveAesCipher?> obtenirChiffrement() {
    final chiffre = _chiffrement;
    if (chiffre != null) return Future.value(chiffre);
    return _chargementEnCours ??= _lireOuCreerChiffrement()
        .then((chiffrement) {
          _chiffrement = chiffrement;
          return chiffrement;
        })
        .whenComplete(() {
          _chargementEnCours = null;
        });
  }

  Future<HiveAesCipher?> _lireOuCreerChiffrement() async {
    try {
      final encodee = await StockageSecurise.lire(_cleStockee);
      Uint8List cle;
      if (encodee == null || encodee.isEmpty) {
        final aleatoire = Random.secure();
        cle = Uint8List.fromList(
          List<int>.generate(32, (_) => aleatoire.nextInt(256)),
        );
        await StockageSecurise.ecrire(_cleStockee, base64Url.encode(cle));
      } else {
        cle = base64Url.decode(encodee);
        if (cle.length != 32) return null;
      }
      return HiveAesCipher(cle);
    } catch (e, stackTrace) {
      developer.log(
        'Accès à la clé AES Hive sécurisée impossible',
        error: e,
        stackTrace: stackTrace,
        name: 'HiveSecurisee',
      );
      return null;
    }
  }

  /// Cipher éphémère pour les boîtes de test; ne pas utiliser en production.
  static HiveAesCipher chiffrementPourTests() {
    return _chiffrementDeTest ??= HiveAesCipher(
      Uint8List.fromList(
        List<int>.generate(32, (_) => Random.secure().nextInt(256)),
      ),
    );
  }
}
