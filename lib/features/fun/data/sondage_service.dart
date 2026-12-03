// lib/features/fun/data/sondage_service.dart
//
// Mini-sondages communautaires (item 4) : lecture du sondage actif et vote,
// via les RPC `sondage_actuel` / `sondage_voter` du script F-32.
//
// Dégradation gracieuse assumée : TOUT échec (script F-32 non exécuté,
// hors-ligne, visiteur non connecté, sondage clos) renvoie null — le module
// se masque alors silencieusement, les blagues/devinettes du panneau
// d'attente restent disponibles. Jamais d'exception remontée à l'écran.

import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/features/fun/domain/sondage.dart';

class SondageService {
  SupabaseClient get _sb => Supabase.instance.client;

  /// Sondage actif pour l'utilisateur connecté, ou null (masqué).
  Future<Sondage?> sondageActuel() async {
    try {
      final data = await _sb.rpc('sondage_actuel');
      return Sondage.depuisJson(data);
    } catch (e) {
      developer.log('sondage_actuel indisponible', error: e, name: 'Sondage');
      return null;
    }
  }

  /// Vote (ou changement de vote) pour [optionId]. Renvoie le sondage mis à
  /// jour, ou null si l'envoi a échoué — l'appelant conserve alors l'état
  /// affiché actuel au lieu d'effacer le module.
  Future<Sondage?> voter(String sondageId, String optionId) async {
    try {
      final data = await _sb.rpc(
        'sondage_voter',
        params: {'p_sondage': sondageId, 'p_option': optionId},
      );
      return Sondage.depuisJson(data);
    } catch (e) {
      developer.log('sondage_voter indisponible', error: e, name: 'Sondage');
      return null;
    }
  }
}
