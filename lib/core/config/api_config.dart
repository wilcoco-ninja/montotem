import 'package:flutter/foundation.dart';
import 'package:montotem/core/utils/app_logger.dart';

/// Configuration centralisée des services externes MONTOTEM
/// (Supabase + KKiaPay). Plus aucun backend Django.
class ApiConfig {
  ApiConfig._();

  // KKiaPay
  static const String kkiapayPublicKey = String.fromEnvironment(
    'KKIAPAY_PUBLIC_KEY',
  );

  static bool get isKkiapaySandbox {
    const value = String.fromEnvironment('KKIAPAY_SANDBOX');
    return value.isEmpty ||
        value.toLowerCase() == 'true' ||
        value == '1' ||
        value.toLowerCase() == 'yes';
  }

  // Supabase
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  static bool get isProduction => kReleaseMode && !isKkiapaySandbox;

  static bool get isDebug => kDebugMode;

  /// Vérifie que les variables critiques sont présentes.
  static bool validateConfig({bool requirePayment = false}) {
    final missing = <String>[];

    if (supabaseUrl.isEmpty) missing.add('SUPABASE_URL');
    if (supabasePublishableKey.isEmpty && supabaseAnonKey.isEmpty) {
      missing.add('SUPABASE_PUBLISHABLE_KEY (ou SUPABASE_ANON_KEY)');
    }
    if (requirePayment && kkiapayPublicKey.isEmpty) {
      missing.add('KKIAPAY_PUBLIC_KEY');
    }

    if (missing.isNotEmpty) {
      AppLog.erreur('ApiConfig', 'Configuration manquante', missing.join(', '));
      return false;
    }
    return true;
  }

  static Map<String, dynamic> getDebugInfo() => {
    'isProduction': isProduction,
    'isDebug': isDebug,
    'isKkiapaySandbox': isKkiapaySandbox,
    'kkiapayConfigured': kkiapayPublicKey.isNotEmpty,
    'supabaseConfigured': supabaseUrl.isNotEmpty,
  };

  static void logConfig() {
    if (!kDebugMode) return;
    AppLog.info(
      'ApiConfig',
      'Environment: ${isProduction ? 'PRODUCTION' : 'DEVELOPMENT'} — '
          'KKiaPay: ${isKkiapaySandbox ? 'Sandbox' : 'Production'} — '
          'Supabase: ${supabaseUrl.isNotEmpty ? 'OK' : 'Missing'}',
    );
  }
}
