import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/network/resilient_http.dart';

void main() {
  group('RetryPolicy.shouldRetry', () {
    const RetryPolicy policy = RetryPolicy(maxAttempts: 3);
    RequestOptions optionsFor(String path) => RequestOptions(path: path);

    test('retente un timeout de connexion', () {
      final DioException error = DioException.connectionTimeout(
        requestOptions: optionsFor('/x'),
        timeout: const Duration(seconds: 10),
      );
      expect(policy.shouldRetry(error, 0), isTrue);
      expect(policy.shouldRetry(error, 1), isTrue);
    });

    test('retente les codes transitoires 408, 429, 502, 503, 504', () {
      for (final int status in const <int>[408, 429, 502, 503, 504]) {
        final DioException error = DioException.badResponse(
          statusCode: status,
          requestOptions: optionsFor('/x'),
          response: Response<dynamic>(
            requestOptions: optionsFor('/x'),
            statusCode: status,
          ),
        );
        expect(policy.shouldRetry(error, 0), isTrue, reason: 'code $status');
      }
    });

    test('ne retente pas une erreur applicative 400 ou 404', () {
      for (final int status in const <int>[400, 404]) {
        final DioException error = DioException.badResponse(
          statusCode: status,
          requestOptions: optionsFor('/x'),
          response: Response<dynamic>(
            requestOptions: optionsFor('/x'),
            statusCode: status,
          ),
        );
        expect(policy.shouldRetry(error, 0), isFalse, reason: 'code $status');
      }
    });

    test('ne retente pas une annulation', () {
      final CancelToken token = CancelToken();
      token.cancel('test');
      final DioException error = DioException.requestCancelled(
        requestOptions: optionsFor('/x'),
        reason: 'test',
      );
      expect(token.isCancelled, isTrue);
      expect(policy.shouldRetry(error, 0), isFalse);
    });

    test('abandonne après maxAttempts appels', () {
      final DioException error = DioException.connectionTimeout(
        requestOptions: optionsFor('/x'),
        timeout: const Duration(seconds: 10),
      );
      expect(policy.shouldRetry(error, 0), isTrue);
      expect(policy.shouldRetry(error, 1), isTrue);
      expect(policy.shouldRetry(error, 2), isFalse);
    });

    test('ne retente pas une erreur non réseau', () {
      expect(policy.shouldRetry(const FormatException('x'), 0), isFalse);
    });
  });

  group('RetryPolicy.delayFor', () {
    test('double le délai puis plafonne', () {
      const RetryPolicy policy = RetryPolicy(
        maxAttempts: 10,
        initialDelay: Duration(milliseconds: 500),
        multiplier: 2.0,
        maxDelay: Duration(seconds: 4),
      );
      expect(policy.delayFor(0).inMilliseconds, 500);
      expect(policy.delayFor(1).inMilliseconds, 1000);
      expect(policy.delayFor(2).inMilliseconds, 2000);
      expect(policy.delayFor(3).inMilliseconds, 4000);
      expect(policy.delayFor(9).inMilliseconds, 4000);
    });

    test('ajoute une gigue bornée, déterministe avec une graine', () {
      final int first = RetryPolicy()
          .delayFor(0, random: Random(42))
          .inMilliseconds;
      final int second = RetryPolicy()
          .delayFor(0, random: Random(42))
          .inMilliseconds;
      expect(second, first);
      // Gigue : entre 0 et 25 % du délai de base (500 ms → gigue ≤ 125).
      expect(first, inInclusiveRange(500, 625));
    });
  });

  group('ResilientHttp', () {
    /// Adaptateur qui échoue [failures] fois en timeout de connexion
    /// puis répond 200. Aucun accès réseau réel.
    class FlakyAdapter implements HttpClientAdapter {
      final int failures;
      int calls = 0;

      FlakyAdapter(this.failures);

      @override
      Future<ResponseBody> fetch(
        RequestOptions options,
        Stream<Uint8List>? requestStream,
        Future<void>? cancelFuture,
      ) async {
        calls += 1;
        if (calls <= failures) {
          throw DioException.connectionTimeout(
            requestOptions: options,
            timeout: const Duration(seconds: 10),
          );
        }
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{'ok': true}),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      }

      @override
      void close({bool force = false}) {}
    }

    ResilientHttp clientWith(FlakyAdapter adapter) => ResilientHttp(
          dio: Dio(BaseOptions(baseUrl: 'https://api.test.local'))
            ..httpClientAdapter = adapter,
          sleep: (_) async {},
          random: Random(7),
        );

    test('retente jusqu au succès après des timeouts', () async {
      final FlakyAdapter adapter = FlakyAdapter(2);
      final ResilientHttp http = clientWith(adapter);

      final Response<Map<String, dynamic>> response =
          await http.get<Map<String, dynamic>>('/ping');

      expect(response.statusCode, 200);
      expect(response.data, <String, dynamic>{'ok': true});
      expect(adapter.calls, 3);
    });

    test('échoue après épuisement des tentatives', () async {
      final FlakyAdapter adapter = FlakyAdapter(5);
      final ResilientHttp http = clientWith(adapter);

      await expectLater(
        http.get<Map<String, dynamic>>('/ping'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 3);
    });

    test('n effectue aucun appel quand la requête est déjà annulée', () async {
      final FlakyAdapter adapter = FlakyAdapter(0);
      final ResilientHttp http = clientWith(adapter);
      final CancelToken token = CancelToken();
      token.cancel('annulé avant appel');

      await expectLater(
        http.get<Map<String, dynamic>>('/ping', cancelToken: token),
        throwsA(
          isA<DioException>().having(
            (DioException e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      expect(adapter.calls, 0);
    });

    test('relance immédiatement une erreur 400 sans reprise', () async {
      final FlakyAdapter adapter = FlakyAdapter(0);
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.test.local'))
        ..httpClientAdapter = _BadRequestAdapter();
      final ResilientHttp http = ResilientHttp(
        dio: dio,
        sleep: (_) async {},
      );

      await expectLater(
        http.get<Map<String, dynamic>>('/ping'),
        throwsA(
          isA<DioException>().having(
            (DioException e) => e.response?.statusCode,
            'status',
            400,
          ),
        ),
      );
      expect(dio.httpClientAdapter is _BadRequestAdapter, isTrue);
      expect(adapter.calls, 0);
    });
  });
}

class _BadRequestAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString('{"error":"bad request"}', 400);
  }

  @override
  void close({bool force = false}) {}
}
