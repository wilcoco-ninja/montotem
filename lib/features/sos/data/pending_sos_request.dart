import 'dart:async';

/// In-memory continuation only; the short lifetime avoids storing SOS details
/// in preferences, URLs, or other durable storage.
class PendingSosRequest {
  const PendingSosRequest({
    required this.vehicleCode,
    required this.panneCode,
    required this.providerId,
    required this.latitude,
    required this.longitude,
    required this.levelCode,
    required this.localLandmark,
    required this.description,
    required this.expiresAt,
  });

  final String vehicleCode;
  final String panneCode;
  final String providerId;
  final double latitude;
  final double longitude;
  final String levelCode;
  final String localLandmark;
  final String description;
  final DateTime expiresAt;
}

class PendingSosRequestStore {
  PendingSosRequestStore({
    DateTime Function()? clock,
    this.lifetime = const Duration(minutes: 10),
  }) : _clock = clock ?? DateTime.now;

  static final instance = PendingSosRequestStore();

  final DateTime Function() _clock;
  final Duration lifetime;
  PendingSosRequest? _pending;
  Timer? _expiryTimer;

  void remember({
    required String vehicleCode,
    required String panneCode,
    required String providerId,
    required double latitude,
    required double longitude,
    required String levelCode,
    required String localLandmark,
    required String description,
  }) {
    if (providerId.trim().isEmpty ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      clear();
      return;
    }

    clear();
    final expiresAt = _clock().add(lifetime);
    _pending = PendingSosRequest(
      vehicleCode: vehicleCode,
      panneCode: panneCode,
      providerId: providerId,
      latitude: latitude,
      longitude: longitude,
      levelCode: levelCode,
      localLandmark: _limit(localLandmark, 200),
      description: _limit(description, 300),
      expiresAt: expiresAt,
    );
    _expiryTimer = Timer(lifetime, clear);
  }

  PendingSosRequest? get pending {
    final request = _pending;
    if (request == null) return null;
    if (!_clock().isBefore(request.expiresAt)) {
      clear();
      return null;
    }
    return request;
  }

  PendingSosRequest? take() {
    final request = pending;
    clear();
    return request;
  }

  void clear() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _pending = null;
  }

  static String _limit(String value, int maxLength) {
    final trimmed = value.trim();
    return trimmed.length <= maxLength
        ? trimmed
        : trimmed.substring(0, maxLength);
  }
}
