import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/utils/app_logger.dart';

String messageErreurUtilisateur(
  BuildContext context,
  Object error, {
  required String source,
  bool ecriture = false,
}) {
  AppLog.erreur(source, 'Échec d’une opération', error);

  final detail = error.toString().toLowerCase();
  final dioError = error is DioException ? error : null;
  final statusCode = dioError?.response?.statusCode;
  final timeout =
      error is TimeoutException ||
      dioError?.type == DioExceptionType.connectionTimeout ||
      dioError?.type == DioExceptionType.sendTimeout ||
      dioError?.type == DioExceptionType.receiveTimeout ||
      detail.contains('timeout') ||
      detail.contains('timed out');

  if (timeout) {
    return context.tr(ecriture ? 'writeTimeoutUncertain' : 'readTimeout');
  }

  if (statusCode == 401 ||
      detail.contains('jwt expired') ||
      detail.contains('session expired') ||
      detail.contains('session expirée') ||
      detail.contains('refresh token expired') ||
      detail.contains('invalid refresh token')) {
    return context.tr('sessionExpired');
  }

  if (statusCode == 403 ||
      detail.contains('42501') ||
      detail.contains('permission denied') ||
      detail.contains('access denied') ||
      detail.contains('accès refusé') ||
      detail.contains('action réservée aux administrateurs') ||
      detail.contains('votre poste ne permet pas') ||
      detail.contains('forbidden')) {
    return context.tr('accessDenied');
  }

  if (dioError?.type == DioExceptionType.connectionError ||
      detail.contains('socketexception') ||
      detail.contains('connexion impossible') ||
      detail.contains('failed host lookup') ||
      detail.contains('network is unreachable') ||
      detail.contains('connection refused') ||
      detail.contains('connection reset')) {
    return context.tr('networkError');
  }

  return context.tr('unexpectedError');
}
