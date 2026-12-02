import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';

/// Politique de reprise pour les appels réseau.
///
/// Objectif LOT 5 : rester fiable sur les réseaux faibles sans surcharger
/// le serveur. Seuls les échecs transitoires sont rejoués (timeouts de
/// connexion, erreurs 5xx/408/429), jamais les erreurs applicatives.
class RetryPolicy {
  /// Nombre maximum d'appels (1 appel initial + [maxAttempts] - 1 reprises).
  final int maxAttempts;

  /// Délai avant la première reprise.
  final Duration initialDelay;

  /// Facteur de croissance exponentielle du délai.
  final double multiplier;

  /// Plafond du délai (hors gigue).
  final Duration maxDelay;

  const RetryPolicy({
    this.maxAttempts = 3,
    this.initialDelay = const Duration(milliseconds: 500),
    this.multiplier = 2.0,
    this.maxDelay = const Duration(seconds: 8),
  })  : assert(maxAttempts >= 1, 'maxAttempts doit valoir au moins 1'),
        assert(initialDelay > Duration.zero, 'initialDelay doit être positif'),
        assert(multiplier > 0, 'multiplier doit être positif'),
        assert(maxDelay >= initialDelay, 'maxDelay doit couvrir initialDelay');

  static const Set<DioExceptionType> _retryableTypes = {
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
    DioExceptionType.connectionError,
  };

  static const Set<int> _retryableStatusCodes = {408, 429, 502, 503, 504};

  /// Décide si [error], survenu après [attempt] appels déjà effectués
  /// (0 pour le premier échec), justifie une nouvelle tentative.
  bool shouldRetry(Object error, int attempt) {
    if (attempt >= maxAttempts - 1) return false;
    if (error is! DioException) return false;
    if (error.type == DioExceptionType.cancel) return false;
    if (_retryableTypes.contains(error.type)) return true;
    final int? status = error.response?.statusCode;
    return status != null && _retryableStatusCodes.contains(status);
  }

  /// Délai d'attente avant la reprise numéro [retryIndex] (0 pour la
  /// première reprise) : backoff exponentiel plafonné, plus une gigue
  /// aléatoire d'un quart du délai pour désynchroniser les clients.
  Duration delayFor(int retryIndex, {Random? random}) {
    final int exponential =
        (initialDelay.inMilliseconds * pow(multiplier, retryIndex)).round();
    final int capped = exponential.clamp(
      initialDelay.inMilliseconds,
      maxDelay.inMilliseconds,
    );
    final int jitterQuota = capped ~/ 4;
    final int jitter =
        random == null ? 0 : random.nextInt(jitterQuota + 1);
    return Duration(milliseconds: capped + jitter);
  }
}

/// Client HTTP résilient : timeouts stricts, reprise avec backoff
/// exponentiel et annulation propagée via [CancelToken].
///
/// Utilisation : chaque service passe une fermeture qui effectue l'appel,
/// [request] s'occupe de la reprise. Aucune donnée de requête n'est
/// modifiée entre deux tentatives (méthodes idempotentes uniquement).
class ResilientHttp {
  /// Délais adaptés aux réseaux mobiles lents : connexion rapide à
  /// abandonner, mais réponse légitimement longue tolérée.
  static const Duration _connectTimeout = Duration(seconds: 10);
  static const Duration _receiveTimeout = Duration(seconds: 20);
  static const Duration _sendTimeout = Duration(seconds: 10);

  final Dio _dio;
  final RetryPolicy policy;
  final Future<void> Function(Duration delay) _sleep;
  final Random _random;

  ResilientHttp({
    Dio? dio,
    RetryPolicy? policy,
    Future<void> Function(Duration delay)? sleep,
    Random? random,
  })  : policy = policy ?? RetryPolicy(),
        _dio = dio ?? _defaultDio(),
        _sleep = sleep ?? _defaultSleep,
        _random = random ?? Random();

  static Dio _defaultDio() => Dio(
        BaseOptions(
          connectTimeout: _connectTimeout,
          receiveTimeout: _receiveTimeout,
          sendTimeout: _sendTimeout,
        ),
      );

  static Future<void> _defaultSleep(Duration delay) =>
      Future<void>.delayed(delay);

  /// Client sous-jacent, à n'utiliser que pour des configurations
  /// supplémentaires (intercepteurs d'authentification, en-têtes).
  Dio get dio => _dio;

  /// Exécute [call] avec reprise selon [policy].
  ///
  /// [cancelToken] est vérifié avant chaque appel et avant chaque reprise :
  /// une annulation interrompt immédiatement le cycle, sans reprise.
  Future<Response<T>> request<T>(
    Future<Response<T>> Function(Dio dio) call, {
    CancelToken? cancelToken,
  }) async {
    var retryIndex = 0;
    RequestOptions lastOptions = RequestOptions(path: '/');
    while (true) {
      _throwIfCancelled(cancelToken, lastOptions);
      try {
        return await call(_dio);
      } on DioException catch (error) {
        lastOptions = error.requestOptions;
        if (!policy.shouldRetry(error, retryIndex)) rethrow;
        final Duration wait = policy.delayFor(retryIndex, random: _random);
        retryIndex += 1;
        await _sleep(wait);
      }
    }
  }

  /// GET résilient avec paramètres de requête et annulation optionnelle.
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) {
    return request<T>(
      (Dio client) => client.get<T>(
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      ),
      cancelToken: cancelToken,
    );
  }

  /// GET résilient sur une [Uri] complète (APIs externes type OSRM).
  Future<Response<T>> getUri<T>(
    Uri uri, {
    CancelToken? cancelToken,
  }) {
    return request<T>(
      (Dio client) => client.getUri<T>(uri, cancelToken: cancelToken),
      cancelToken: cancelToken,
    );
  }

  void _throwIfCancelled(CancelToken? cancelToken, RequestOptions options) {
    if (cancelToken == null || !cancelToken.isCancelled) return;
    throw DioException.requestCancelled(
      requestOptions: cancelToken.cancelError?.requestOptions ?? options,
      reason: cancelToken.cancelError?.message ?? 'requête annulée',
    );
  }
}
