import 'dart:developer' as developer;

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:montotem/core/utils/app_request_timeout.dart';
import 'package:montotem/features/rides/domain/ride_tariff.dart';

class RideTariffsUnavailableException implements Exception {
  const RideTariffsUnavailableException();
}

class RideTariffService {
  SupabaseClient get _sb => Supabase.instance.client;

  Future<RideTariffs> charger() async {
    if (_sb.auth.currentSession == null) {
      throw const RideTariffsUnavailableException();
    }

    try {
      final rows = await _sb
          .from('app_config')
          .select('key, value_int')
          .inFilter('key', RideTariffs.cles)
          .timeout(appRequestTimeout);
      return RideTariffs.fromRows(rows);
    } catch (error, stackTrace) {
      developer.log(
        'Chargement des tarifs courses impossible',
        error: error,
        stackTrace: stackTrace,
        name: 'RideTariffService',
      );
      rethrow;
    }
  }
}
