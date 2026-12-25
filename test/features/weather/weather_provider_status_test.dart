import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/features/weather/data/weather_service.dart';

void main() {
  test(
    'termine le chargement et conserve la dernière météo en cas d’échec',
    () async {
      final service = _FakeWeatherService();
      final provider = WeatherProvider(service: service);
      addTearDown(provider.dispose);

      provider.surveiller(6.40534, 2.30184);
      await Future<void>.delayed(Duration.zero);
      expect(provider.chargement, isFalse);
      expect(provider.actuelle, same(service.weather));
      expect(provider.erreur, isFalse);

      service.fail = true;
      await provider.rafraichir();

      expect(provider.chargement, isFalse);
      expect(provider.actuelle, same(service.weather));
      expect(provider.erreur, isTrue);
      expect(provider.donneesEnCache, isTrue);
      expect(provider.indisponible, isFalse);
    },
  );
}

class _FakeWeatherService implements WeatherService {
  final weather = WeatherData(
    temperature: 29,
    feelsLike: 30,
    humidity: 70,
    windSpeed: 10,
    description: 'Variable',
    condition: WeatherCondition.unknown,
    timestamp: DateTime.now(),
    cloudCoverPercent: 45,
  );
  bool fail = false;

  @override
  Future<WeatherData?> tryGetWeather({
    required double latitude,
    required double longitude,
    bool forceRefresh = false,
  }) async {
    if (fail) throw StateError('offline');
    return weather;
  }

  @override
  Future<PrevisionMeteo?> tryGetPrevisions({
    required double latitude,
    required double longitude,
  }) async {
    if (fail) throw StateError('offline');
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
