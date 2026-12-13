class RouteContinuation {
  RouteContinuation._();

  static const sosAssistant = '/assistant/panne';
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
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != sosAssistant) {
      return null;
    }
    return sosAssistant;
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
    return uri.replace(
      queryParameters: {...uri.queryParameters, 'next': safeDestination},
    ).toString();
  }

  static String resume(String? destination) {
    final safeDestination = validate(destination);
    final pendingDestination = takePending();
    clearPending();
    return pendingDestination != null &&
            pendingDestination == safeDestination
        ? pendingDestination
        : '/';
  }
}
