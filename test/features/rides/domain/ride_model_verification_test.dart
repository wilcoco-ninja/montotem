import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:montotem/features/rides/domain/ride_model.dart';

Map<String, dynamic> _jsonCourse({Map<String, dynamic>? plus}) =>
    <String, dynamic>{
      'id': 'r1',
      'status': 'accepted',
      'service_kind': 'zemidjan',
      'payment_method': 'cash',
      'client_id': 'c1',
      'provider_id': 'a1b2c3d4-0000-0000-0000-000000000000',
      'fare_fcfa': 1000,
      'distance_m': 2500,
      'pickup_lat': 6.37,
      'pickup_lng': 2.42,
      'dropoff_lat': 6.35,
      'dropoff_lng': 2.44,
      'created_at': '2026-01-01T10:00:00Z',
      'client_name': 'Client Test',
      'provider_name': 'Conducteur Test',
      ...?plus,
    };

void main() {
  group('Ride.fromJson — vérification du conducteur (item 4, F-32)', () {
    test('parse photo, plaque et code de sécurité', () {
      final r = Ride.fromJson(
        _jsonCourse(
          plus: <String, dynamic>{
            'provider_photo': 'avatars/providers/a1b2/photo.jpg',
            'provider_plaque': 'RB-1234-BJ',
            'otp_code': '042157',
            'otp_expires_at': '2026-01-01T13:00:00Z',
          },
        ),
      );

      expect(r.providerPhoto, 'avatars/providers/a1b2/photo.jpg');
      expect(r.providerPlaque, 'RB-1234-BJ');
      expect(r.otpCode, '042157');
      expect(r.otpExpiresAt, isNotNull);
    });

    test('champs absents (ancien serveur sans F-32) → null, sans plantage', () {
      final r = Ride.fromJson(_jsonCourse());

      expect(r.providerPhoto, isNull);
      expect(r.providerPlaque, isNull);
      expect(r.otpCode, isNull);
      expect(r.providerPoint, isNull);
    });

    test(
      'provider_photo vide est géré par l\u2019écran (trim) sans erreur',
      () {
        final r = Ride.fromJson(
          _jsonCourse(
            plus: <String, dynamic>{
              'provider_photo': '',
              'provider_plaque': '',
            },
          ),
        );

        expect(r.providerPhoto, '');
        expect(r.providerPlaque, '');
      },
    );

    test('position du conducteur toujours parsée pour la distance < 100 m', () {
      final r = Ride.fromJson(
        _jsonCourse(
          plus: <String, dynamic>{
            'provider_lat': 6.3705,
            'provider_lng': 2.4205,
          },
        ),
      );

      expect(r.providerPoint, isA<LatLng>());
      expect(r.providerPoint!.latitude, closeTo(6.3705, 1e-9));
    });
  });
}
