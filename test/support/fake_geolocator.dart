import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class FakeGeolocator {
  static const MethodChannel _methods = MethodChannel(
    'flutter.baseflow.com/geolocator',
  );
  static const EventChannel _positions = EventChannel(
    'flutter.baseflow.com/geolocator_updates',
  );
  static const EventChannel _serviceStatus = EventChannel(
    'flutter.baseflow.com/geolocator_service_updates',
  );

  static final Position _position = Position(
    latitude: 6.3703,
    longitude: 2.3912,
    timestamp: DateTime.utc(2026),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
    hasAccuracy: true,
  );

  static void install(TestDefaultBinaryMessenger messenger) {
    messenger.setMockMethodCallHandler(_methods, _handleMethodCall);
    messenger.setMockStreamHandler(
      _positions,
      MockStreamHandler.inline(
        onListen: (_, events) => events.success(_position.toJson()),
      ),
    );
    messenger.setMockStreamHandler(
      _serviceStatus,
      MockStreamHandler.inline(
        onListen: (_, events) => events.success(ServiceStatus.enabled.index),
      ),
    );
  }

  static void uninstall(TestDefaultBinaryMessenger messenger) {
    messenger.setMockMethodCallHandler(_methods, null);
    messenger.setMockStreamHandler(_positions, null);
    messenger.setMockStreamHandler(_serviceStatus, null);
  }

  static Future<Object?> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'isLocationServiceEnabled':
        return true;
      case 'checkPermission':
      case 'requestPermission':
        return 2;
      case 'getLastKnownPosition':
        return null;
      case 'getCurrentPosition':
        return _position.toJson();
      case 'getLocationAccuracy':
        return LocationAccuracyStatus.precise.index;
      case 'openAppSettings':
      case 'openLocationSettings':
        return true;
      default:
        throw MissingPluginException(
          'Méthode Geolocator non simulée : ${call.method}',
        );
    }
  }
}
