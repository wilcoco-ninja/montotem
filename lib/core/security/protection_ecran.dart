import 'dart:async';

import 'package:flutter/services.dart';

/// Protection des écrans sensibles contre la capture d'écran, l'écran
/// d'enregistrement et l'aperçu du multitâche (documents KYC, wallet,
/// paiement).
///
/// Android : FLAG_SECURE posé/retiré via le canal natif
/// `montotem/protection_ecran` (MainActivity). iOS : le système ne propose
/// aucun équivalent fiable — sur cette plateforme les appels sont sans effet
/// et la protection reste documentée comme partielle (voir docs sécurité).
///
/// Les échecs (web, iOS, plugin absent) sont silencieux : la protection
/// écran est une défense en profondeur, jamais une condition fonctionnelle.
abstract final class ProtectionEcran {
  static const MethodChannel _canal = MethodChannel(
    'montotem/protection_ecran',
  );

  /// Interdit la capture d'écran sur l'écran courant.
  static Future<void> activer() => _invoquer('activer');

  /// Rétablit la capture d'écran en quittant l'écran sensible.
  static Future<void> desactiver() => _invoquer('desactiver');

  static Future<void> _invoquer(String methode) async {
    try {
      await _canal.invokeMethod<bool>(methode);
    } on PlatformException {
      // Plateforme sans implémentation du canal : aucune action possible.
    } on MissingPluginException {
      // Web, tests, ou canal non enregistré : ignorer.
    }
  }
}
