import 'dart:async';

const Duration adminRequestTimeout = Duration(seconds: 15);

Future<T> avecDelaiAdmin<T>(Future<T> requete) =>
    requete.timeout(adminRequestTimeout);
