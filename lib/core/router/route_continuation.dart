class RouteContinuation {
  RouteContinuation._();

  static const sosAssistant = '/assistant/panne';
  static const _rideKinds = {'zemidjan', 'tricycle_passenger', 'tricycle_fret'};
  static const _lifetime = Duration(minutes: 10);
  static String? _pendingDestination;
  static DateTime? _pendingExpiresAt;

  static void remember(String? destination) {
    _pendingDestination = validate(destination);
    _pendingExpiresAt = _pendingDestination == null
        ? null
        : DateTime.now().add(_lifetime);
  }

  static String? takePending() {
    if (_pendingExpiresAt == null ||
        !DateTime.now().isBefore(_pendingExpiresAt!)) {
      clearPending();
      return null;
    }
    final destination = validate(_pendingDestination);
    _pendingDestination = null;
    _pendingExpiresAt = null;
    return destination;
  }

  static void clearPending() {
    _pendingDestination = null;
    _pendingExpiresAt = null;
  }

  static String? validate(String? destination) {
    if (destination == null || destination.isEmpty) return null;
    final uri = Uri.tryParse(destination);
    if (uri == null ||
        uri.hasScheme ||
        uri.hasAuthority ||
        uri.hasFragment ||
        (uri.path != sosAssistant && uri.path != '/ride/new')) {
      return null;
    }
    if (uri.path == sosAssistant) {
      return uri.hasQuery ? null : sosAssistant;
    }

    const allowedParameters = {
      'kind',
      'departLat',
      'departLon',
      'arriveeLat',
      'arriveeLon',
    };
    final parameters = uri.queryParametersAll;
    if (parameters.keys.any((key) => !allowedParameters.contains(key))) {
      return null;
    }

    String? singleValue(String key) {
      final values = parameters[key];
      if (values == null || values.length != 1 || values.single.isEmpty) {
        return null;
      }
      return values.single;
    }

    final kind = singleValue('kind');
    if (kind == null || !_rideKinds.contains(kind)) return null;
    final normalized = <String, String>{'kind': kind};

    for (final (latitudeKey, longitudeKey) in [
      ('departLat', 'departLon'),
      ('arriveeLat', 'arriveeLon'),
    ]) {
      final hasLatitude = parameters.containsKey(latitudeKey);
      final hasLongitude = parameters.containsKey(longitudeKey);
      if (hasLatitude != hasLongitude) return null;
      if (!hasLatitude) continue;

      final latitude = double.tryParse(singleValue(latitudeKey) ?? '');
      final longitude = double.tryParse(singleValue(longitudeKey) ?? '');
      if (!_validCoordinate(latitude, -90, 90) ||
          !_validCoordinate(longitude, -180, 180)) {
        return null;
      }
      normalized[latitudeKey] = latitude.toString();
      normalized[longitudeKey] = longitude.toString();
    }

    return Uri(path: '/ride/new', queryParameters: normalized).toString();
  }

  static bool _validCoordinate(double? value, double minimum, double maximum) =>
      value != null && value.isFinite && value >= minimum && value <= maximum;

  static String rideRequest({
    required String kind,
    required double departLat,
    required double departLon,
    required double arriveeLat,
    required double arriveeLon,
  }) {
    final route = Uri(
      path: '/ride/new',
      queryParameters: {
        'kind': kind,
        'departLat': departLat.toString(),
        'departLon': departLon.toString(),
        'arriveeLat': arriveeLat.toString(),
        'arriveeLon': arriveeLon.toString(),
      },
    ).toString();
    final validRoute = validate(route);
    if (validRoute == null) {
      throw ArgumentError.value(route, 'rideRequest', 'Invalid ride request');
    }
    return validRoute;
  }

  static String append(String route, String? destination) {
    final safeDestination = validate(destination);
    if (safeDestination == null) return route;
    final uri = Uri.parse(route);
    if (!const {
      '/login',
      '/register/client',
      '/register/quick/name',
      '/register/client/email',
    }.contains(uri.path)) {
      return route;
    }
    remember(safeDestination);
    return uri
        .replace(
          queryParameters: {...uri.queryParameters, 'next': safeDestination},
        )
        .toString();
  }

  static String resume(String? destination) {
    final safeDestination = validate(destination);
    final pendingDestination = takePending();
    clearPending();
    return pendingDestination != null && pendingDestination == safeDestination
        ? pendingDestination
        : '/';
  }
}
