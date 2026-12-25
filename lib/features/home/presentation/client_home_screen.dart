import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/core/utils/user_error_message.dart';
import 'package:montotem/features/auth/data/location_service.dart';
import 'package:montotem/features/home/domain/solar_position.dart';
import 'package:montotem/features/home/domain/solar_lunar_service.dart';
import 'package:montotem/features/weather/application/weather_provider.dart';
import 'package:montotem/features/weather/data/weather_service.dart';

class ClientHomeScreen extends StatefulWidget {
  const ClientHomeScreen({
    super.key,
    required this.onStart,
    this.locationService,
  });

  final VoidCallback onStart;
  final LocationService? locationService;

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

enum _GpsState { loading, error, unavailable, success }

class _ClientHomeScreenState extends State<ClientHomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _orbitController;
  late final AnimationController _recenterController;
  late final AnimationController _totemController;
  late final ValueNotifier<PlanetTelemetry?> _telemetry;
  late final ValueNotifier<SolarPosition> _solarPosition;
  late final LocationService _locationService;
  WeatherProvider? _weatherProvider;
  // ignore: cancel_subscriptions
  StreamSubscription<Position>? _positionSubscription;
  Timer? _positionTimeoutTimer;
  Completer<Position>? _positionRequestCompleter;
  Timer? _clockTimer;
  int _positionStreamGeneration = 0;
  double? _latitude;
  double? _longitude;
  bool _animationsDisabled = false;
  bool _appActive = true;
  bool _hasGpsFix = false;
  bool _assistantStarted = false;
  _GpsState _gpsState = _GpsState.loading;
  String? _locationErrorMessage;
  bool _locationRequestInProgress = false;
  bool _gpsAuthorized = false;
  bool _weatherRetryInProgress = false;
  bool _weatherRetryFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _locationService = widget.locationService ?? LocationService();
    _weatherProvider = Provider.of<WeatherProvider?>(context, listen: false);
    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 72),
    );
    _recenterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _totemController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _telemetry = ValueNotifier<PlanetTelemetry?>(null);
    _solarPosition = ValueNotifier<SolarPosition>(
      SolarPosition.at(DateTime.now()),
    );
    _weatherProvider?.addListener(_actualiserTelemetry);
    unawaited(_demanderPosition());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.disableAnimationsOf(context);
    if (_animationsDisabled) {
      _orbitController
        ..stop()
        ..value = 0.5;
      if (_hasGpsFix) {
        _recenterController
          ..stop()
          ..value = 1;
        _totemController
          ..stop()
          ..value = 1;
      }
    }
    _synchroniserActivite();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    if (_appActive) {
      final now = DateTime.now();
      _actualiserTelemetry(now);
      _solarPosition.value = SolarPosition.at(now);
      if (!_hasGpsFix && !_locationRequestInProgress) {
        unawaited(_demanderPosition());
      }
      _demarrerFluxPosition();
    } else {
      _suspendreFluxPosition();
      _interrompreRequetePosition();
    }
    _synchroniserActivite();
  }

  void _synchroniserActivite() {
    if (_appActive && !_animationsDisabled) {
      if (!_orbitController.isAnimating) _orbitController.repeat();
      _clockTimer ??= Timer.periodic(const Duration(minutes: 1), (_) {
        final now = DateTime.now();
        _solarPosition.value = SolarPosition.at(now);
        _actualiserTelemetry(now);
      });
    } else {
      _orbitController.stop();
      _clockTimer?.cancel();
      _clockTimer = null;
      if (_animationsDisabled && _hasGpsFix) {
        _recenterController
          ..stop()
          ..value = 1;
        _totemController
          ..stop()
          ..value = 1;
      }
    }
  }

  Future<void> _demanderPosition() async {
    if (_locationRequestInProgress || !mounted) return;
    _locationRequestInProgress = true;
    setState(() {
      _gpsState = _GpsState.loading;
      _locationErrorMessage = null;
    });

    try {
      final position = await _obtenirPositionAvecTimeout();
      if (!mounted || !_appActive) return;
      if (_appliquerPosition(position)) {
        _gpsAuthorized = true;
        _demarrerFluxPosition();
      }
    } catch (error) {
      if (mounted) {
        final convertedMessage = messageErreurUtilisateur(
          context,
          error,
          source: 'ClientHome.gps',
          ecriture: false,
        );
        setState(() {
          _gpsState = error is LocationPermissionException
              ? _GpsState.unavailable
              : _GpsState.error;
          _locationErrorMessage =
              error is LocationTimeoutException || error is TimeoutException
              ? context.tr('planetLocationTimeout')
              : convertedMessage;
        });
      }
    } finally {
      _locationRequestInProgress = false;
    }
  }

  void _interrompreRequetePosition() {
    final completer = _positionRequestCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(
        StateError('La recherche GPS a été suspendue en arrière-plan.'),
      );
    }
  }

  Future<Position> _obtenirPositionAvecTimeout() {
    final completer = Completer<Position>();
    final timer = Timer(const Duration(seconds: 15), () {
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('La recherche GPS a dépassé 15 secondes.'),
        );
      }
    });
    _positionTimeoutTimer = timer;
    _positionRequestCompleter = completer;

    unawaited(
      _locationService.getCurrentLocation().then<void>(
        (position) {
          if (!completer.isCompleted) completer.complete(position);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
      ),
    );

    return completer.future.whenComplete(() {
      timer.cancel();
      if (identical(_positionTimeoutTimer, timer)) {
        _positionTimeoutTimer = null;
      }
      if (identical(_positionRequestCompleter, completer)) {
        _positionRequestCompleter = null;
      }
    });
  }

  bool _appliquerPosition(Position position) {
    if (!mounted) return false;
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude < -90 ||
        position.latitude > 90 ||
        position.longitude < -180 ||
        position.longitude > 180 ||
        position.isMocked) {
      _signalerErreurGps(
        const FormatException('Le flux GPS a fourni une position non valide.'),
        StackTrace.current,
      );
      return false;
    }

    final firstFix = !_hasGpsFix;
    setState(() {
      _latitude = position.latitude;
      _longitude = position.longitude;
      _hasGpsFix = true;
      _gpsState = _GpsState.success;
      _locationErrorMessage = null;
    });
    _surveillerMeteo(position.latitude, position.longitude);
    _actualiserTelemetry();
    if (firstFix) {
      if (_animationsDisabled) {
        _recenterController.value = 1;
        _totemController.value = 1;
      } else {
        _recenterController.forward(from: 0);
        _totemController.forward(from: 0);
      }
    }
    _synchroniserActivite();
    return true;
  }

  void _surveillerMeteo(double latitude, double longitude) {
    _weatherProvider?.surveiller(latitude, longitude);
  }

  void _demarrerFluxPosition() {
    if (!_appActive ||
        !_gpsAuthorized ||
        _positionSubscription != null ||
        !mounted) {
      return;
    }
    try {
      final generation = ++_positionStreamGeneration;
      _positionSubscription = _locationService.watchPosition().listen(
        (position) {
          if (generation != _positionStreamGeneration || !_appActive) return;
          _appliquerPosition(position);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (generation != _positionStreamGeneration) return;
          final failedSubscription = _positionSubscription;
          _positionSubscription = null;
          if (failedSubscription != null) {
            unawaited(_annulerFluxPosition(failedSubscription));
          }
          _signalerErreurGps(error, stackTrace);
        },
        onDone: () {
          if (generation != _positionStreamGeneration) return;
          _positionSubscription = null;
          if (_appActive && mounted && _gpsAuthorized) {
            _signalerErreurGps(
              StateError('Le flux GPS s’est terminé.'),
              StackTrace.current,
            );
          }
        },
      );
    } catch (error, stackTrace) {
      _signalerErreurGps(error, stackTrace);
    }
  }

  void _signalerErreurGps(Object error, StackTrace stackTrace) {
    developer.log(
      'Mise à jour de la position de l’accueil impossible',
      error: error,
      stackTrace: stackTrace,
      name: 'ClientPlanet',
    );
    if (!mounted) return;
    final message = messageErreurUtilisateur(
      context,
      error,
      source: 'ClientHome.gpsStream',
      ecriture: false,
    );
    setState(() {
      _gpsState = error is LocationPermissionException
          ? _GpsState.unavailable
          : _GpsState.error;
      _locationErrorMessage = message;
    });
  }

  void _suspendreFluxPosition() {
    _positionStreamGeneration++;
    final subscription = _positionSubscription;
    _positionSubscription = null;
    if (subscription != null) unawaited(_annulerFluxPosition(subscription));
  }

  Future<void> _annulerFluxPosition(
    StreamSubscription<Position> subscription,
  ) async {
    try {
      await subscription.cancel();
    } catch (error, stackTrace) {
      developer.log(
        'Arrêt du flux GPS impossible',
        error: error,
        stackTrace: stackTrace,
        name: 'ClientPlanet',
      );
    }
  }

  Future<void> _rafraichirMeteo() async {
    if (_weatherRetryInProgress || !mounted) return;
    final provider =
        _weatherProvider ??
        Provider.of<WeatherProvider?>(context, listen: false);
    if (provider == null) return;
    _weatherRetryInProgress = true;
    setState(() => _weatherRetryFailed = false);
    try {
      await provider.rafraichir();
    } catch (error, stackTrace) {
      developer.log(
        'Actualisation météo de l’accueil impossible',
        error: error,
        stackTrace: stackTrace,
        name: 'ClientPlanet',
      );
      if (mounted) setState(() => _weatherRetryFailed = true);
    } finally {
      _weatherRetryInProgress = false;
      if (mounted) setState(() {});
    }
  }

  PlanetTelemetry? _calculerTelemetry(DateTime instant) {
    final latitude = _latitude;
    final longitude = _longitude;
    if (latitude == null || longitude == null) return null;
    final weather = _weatherProvider?.actuelle;
    final offsetSeconds = weather?.utcOffsetSeconds;
    return const SolarLunarService().calculate(
      latitude: latitude,
      longitude: longitude,
      instant: instant,
      utcOffset: offsetSeconds == null
          ? instant.timeZoneOffset
          : Duration(seconds: offsetSeconds),
      clearSkyConfirmed: _isClearSky(weather),
      cloudCoverPercent: weather?.cloudCoverPercent,
    );
  }

  void _actualiserTelemetry([DateTime? instant]) {
    final telemetry = _calculerTelemetry(instant ?? DateTime.now());
    _telemetry.value = telemetry;
  }

  void _demarrerAssistant() {
    if (_assistantStarted) return;
    _assistantStarted = true;
    widget.onStart();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _weatherProvider?.removeListener(_actualiserTelemetry);
    _clockTimer?.cancel();
    _positionTimeoutTimer?.cancel();
    final pendingPositionRequest = _positionRequestCompleter;
    _positionTimeoutTimer = null;
    _positionRequestCompleter = null;
    if (pendingPositionRequest != null && !pendingPositionRequest.isCompleted) {
      pendingPositionRequest.completeError(
        StateError('La vue d’accueil a été fermée.'),
      );
    }
    _suspendreFluxPosition();
    _telemetry.dispose();
    _solarPosition.dispose();
    _totemController.dispose();
    _recenterController.dispose();
    _orbitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = AppLocalizationsScope.of(context).tr;
    final weatherProvider = context.watch<WeatherProvider?>();
    final weather = weatherProvider?.actuelle;
    final latitude = _latitude;
    final longitude = _longitude;
    final gpsLocationLabel = latitude == null || longitude == null
        ? null
        : tr('planetLocationCoordinates')
              .replaceAll('{latitude}', latitude.toStringAsFixed(3))
              .replaceAll('{longitude}', longitude.toStringAsFixed(3));
    final locationLabel = switch (_gpsState) {
      _GpsState.loading => tr('planetLocationLoading'),
      _GpsState.error =>
        _hasGpsFix
            ? '${tr('planetLocationUpdatesPaused')} · $gpsLocationLabel'
            : _locationErrorMessage ?? tr('planetLocationError'),
      _GpsState.unavailable => tr('planetLocationUnavailable'),
      _GpsState.success => gpsLocationLabel ?? tr('planetLocationSuccess'),
    };
    final scenePositionLabel = _hasGpsFix
        ? gpsLocationLabel ?? tr('planetLocationSuccess')
        : _gpsState == _GpsState.loading
        ? tr('clientOrbitalSceneLoading')
        : tr('clientOrbitalSceneUnavailable');
    final sceneSemanticsLabel = _hasGpsFix
        ? tr('clientOrbitalSceneSemantics')
        : tr('clientOrbitalSceneLabel');
    final background = theme.brightness == Brightness.dark
        ? Colors.black
        : theme.scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: background,
      body: DecoratedBox(
        decoration: theme.brightness == Brightness.dark
            ? const BoxDecoration(color: Colors.black)
            : BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    theme.colorScheme.surface,
                    Color.lerp(background, theme.colorScheme.surface, 0.45)!,
                  ],
                ),
              ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 44,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          image: true,
                          label:
                              '$sceneSemanticsLabel · '
                              '$scenePositionLabel',
                          child: ExcludeSemantics(
                            child: RepaintBoundary(
                              child: SizedBox(
                                height: math.min(
                                  300.0,
                                  constraints.maxHeight * 0.38,
                                ),
                                child: CustomPaint(
                                  key: const Key(
                                    'client_orbital_scene_painter',
                                  ),
                                  painter: _OrbitalScenePainter(
                                    animation: _orbitController,
                                    recenter: _recenterController,
                                    totem: _totemController,
                                    telemetry: _telemetry,
                                    solarPosition: _solarPosition,
                                    latitude: _latitude,
                                    longitude: _longitude,
                                    hasGpsFix:
                                        _hasGpsFix &&
                                        _gpsState == _GpsState.success,
                                    gpsLoading: _gpsState == _GpsState.loading,
                                    cloudCoverPercent:
                                        weather?.cloudCoverPercent,
                                    weatherCondition: weather?.condition,
                                    brightness: theme.brightness,
                                    surface: theme.colorScheme.surface,
                                    primary: theme.colorScheme.primary,
                                    secondary: theme.colorScheme.secondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          tr('clientOrbitalTitle'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          tr('clientOrbitalSubtitle'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Semantics(
                          label: tr('clientLocationStatusSemantics'),
                          liveRegion: true,
                          child: Row(
                            children: [
                              Icon(
                                _gpsState == _GpsState.success
                                    ? Icons.my_location_rounded
                                    : Icons.location_searching_rounded,
                                size: 18,
                                color: _gpsState == _GpsState.error
                                    ? theme.colorScheme.error
                                    : _gpsState == _GpsState.success
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  locationLabel,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (_gpsState == _GpsState.loading)
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              else if (_gpsState == _GpsState.error ||
                                  _gpsState == _GpsState.unavailable)
                                IconButton(
                                  tooltip: tr('clientRetryLocationSemantics'),
                                  onPressed: _locationRequestInProgress
                                      ? null
                                      : () => unawaited(_demanderPosition()),
                                  icon: const Icon(Icons.refresh_rounded),
                                  constraints: const BoxConstraints.tightFor(
                                    width: 48,
                                    height: 48,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (weatherProvider != null) ...[
                          const SizedBox(height: 2),
                          _WeatherSyncStatus(
                            provider: weatherProvider,
                            retryFailed: _weatherRetryFailed,
                            retryInProgress: _weatherRetryInProgress,
                            onRetry: () => unawaited(_rafraichirMeteo()),
                          ),
                        ],
                        const SizedBox(height: 28),
                        Semantics(
                          button: true,
                          label: tr('clientStartAssistantSemantics'),
                          onTap: _demarrerAssistant,
                          child: SizedBox(
                            height: 60,
                            child: FilledButton.icon(
                              key: const Key('client_start_assistant'),
                              onPressed: _demarrerAssistant,
                              icon: const Icon(Icons.explore_rounded),
                              label: Text(tr('clientStartAssistant')),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _isClearSky(WeatherData? weather) {
    if (weather == null || weather.cloudCoverPercent == null) return false;
    final code = int.tryParse(weather.iconCode ?? '');
    return (code == 0 || code == 1) && weather.cloudCoverPercent! <= 20;
  }
}

class _WeatherSyncStatus extends StatelessWidget {
  const _WeatherSyncStatus({
    required this.provider,
    required this.retryFailed,
    required this.retryInProgress,
    required this.onRetry,
  });

  final WeatherProvider provider;
  final bool retryFailed;
  final bool retryInProgress;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tr = AppLocalizationsScope.of(context).tr;
    final unavailable = provider.indisponible || retryFailed;
    final cached = provider.donneesEnCache;
    final message = provider.chargement
        ? tr('planetWeatherLoading')
        : cached
        ? tr('planetWeatherCached')
        : unavailable
        ? tr('planetWeatherUnavailable')
        : provider.actuelle == null
        ? tr('planetWeatherWaiting')
        : tr('planetWeatherSynced');

    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Icon(
            unavailable || cached
                ? Icons.cloud_off_rounded
                : provider.chargement
                ? Icons.cloud_sync_rounded
                : Icons.cloud_rounded,
            size: 18,
            color: unavailable
                ? theme.colorScheme.error
                : theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (unavailable || cached)
            IconButton(
              tooltip: tr('planetRetryWeather'),
              onPressed: retryInProgress ? null : onRetry,
              icon: const Icon(Icons.refresh_rounded),
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            )
          else if (provider.chargement)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }
}

class _OrbitalScenePainter extends CustomPainter {
  _OrbitalScenePainter({
    required this.animation,
    required this.recenter,
    required this.totem,
    required this.telemetry,
    required this.solarPosition,
    required this.latitude,
    required this.longitude,
    required this.hasGpsFix,
    required this.gpsLoading,
    required this.cloudCoverPercent,
    required this.weatherCondition,
    required this.brightness,
    required this.surface,
    required this.primary,
    required this.secondary,
  }) : super(
         repaint: Listenable.merge([
           animation,
           recenter,
           totem,
           telemetry,
           solarPosition,
         ]),
       );

  static const double _degreesToRadians = math.pi / 180;
  static const double _africaViewLatitude = 5;
  static const double _africaViewLongitude = 18;
  static const double _oscillationDegrees = 15;

  static const List<(double, double)> _africaCoast = [
    (37.1, -8.7),
    (32.5, -5.0),
    (28.0, -13.0),
    (22.0, -17.0),
    (16.0, -16.5),
    (12.0, -17.0),
    (10.0, -14.0),
    (5.0, -8.0),
    (4.0, -2.0),
    (5.5, 2.5),
    (4.0, 9.0),
    (2.0, 11.0),
    (-5.0, 12.0),
    (-12.0, 13.0),
    (-18.0, 12.0),
    (-26.0, 15.0),
    (-34.8, 19.0),
    (-30.0, 29.0),
    (-25.0, 33.0),
    (-17.0, 35.0),
    (-10.0, 40.0),
    (-2.0, 41.0),
    (5.0, 43.0),
    (11.0, 51.0),
    (15.0, 45.0),
    (22.0, 38.0),
    (30.0, 33.0),
    (32.0, 25.0),
    (37.0, 10.0),
  ];

  static const List<(double, double)> _cities = [
    (6.37, 2.39),
    (6.52, 3.38),
    (5.56, -0.20),
    (5.35, -4.01),
    (14.69, -17.44),
    (-1.29, 36.82),
    (9.03, 38.74),
    (30.04, 31.24),
    (-4.32, 15.31),
    (-26.20, 28.04),
  ];

  static const List<(double, double)> _beninBorder = [
    (11.9, 2.8),
    (11.9, 3.8),
    (10.8, 3.8),
    (10.5, 3.6),
    (9.0, 3.5),
    (7.5, 3.0),
    (6.2, 2.7),
    (6.2, 1.6),
    (6.5, 1.6),
    (7.0, 1.8),
    (7.6, 1.5),
    (8.2, 1.4),
    (9.0, 1.4),
    (10.4, 1.4),
    (11.0, 1.5),
    (11.9, 1.8),
  ];

  final Paint _starPaint = Paint()..strokeWidth = 1.1;
  final Paint _orbitPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1;
  final Paint _globePaint = Paint();
  final Paint _africaShadowPaint = Paint();
  final Paint _africaPaint = Paint();
  final Paint _africaStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.1;
  final Paint _beninPaint = Paint()
    ..color = Totem.safran.withValues(alpha: 0.3);
  final Paint _beninStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..color = Totem.safran;
  final Paint _shadePaint = Paint();
  final Paint _terminatorGlowPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5
    ..strokeCap = StrokeCap.round;
  final Paint _terminatorPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..strokeCap = StrokeCap.round;
  final Paint _meridianPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4
    ..strokeCap = StrokeCap.round
    ..color = Totem.lagunePale.withValues(alpha: 0.75);
  final Paint _rimPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..color = Totem.lagunePale.withValues(alpha: 0.8);
  final Paint _longitudePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1;
  final Paint _cloudPaint = Paint();
  final Paint _lightsPaint = Paint();
  final Paint _locationHaloPaint = Paint();
  final Paint _locationPaint = Paint();
  final Paint _locationCorePaint = Paint();
  final Paint _moonPaint = Paint();
  final Paint _moonShadowPaint = Paint();
  final Paint _moonStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.7;
  final Paint _mastPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.8
    ..strokeCap = StrokeCap.round
    ..color = Totem.safran;
  final Paint _mastTopPaint = Paint()..color = Totem.safran;
  final Paint _intentionsPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..strokeCap = StrokeCap.round
    ..color = Totem.safran.withValues(alpha: 0.72);
  final Paint _wavePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4
    ..color = Totem.safran.withValues(alpha: 0.5);
  final Path _spherePath = Path();
  final Path _africaPathCache = Path();
  final Path _africaShadowPath = Path();
  final Path _beninPathCache = Path();
  final Path _terminatorPath = Path();
  final Path _meridianPath = Path();
  final Path _intentionPath = Path();
  Size? _preparedSize;
  Rect? _globeRect;
  Rect? _shadeRect;
  Rect? _orbitRectPrimary;
  Rect? _orbitRectSecondary;
  List<Offset> _starPoints = const [];
  Shader? _globeShader;
  Shader? _shadeShader;
  Size? _africaSizeKey;
  double? _africaLatitudeKey;
  double? _africaLongitudeKey;
  double? _africaRadiusKey;
  double _cameraLatitude = _africaViewLatitude;
  double _cameraLongitude = _africaViewLongitude;
  Shader? _terminatorShader;

  final Animation<double> animation;
  final Animation<double> recenter;
  final Animation<double> totem;
  final ValueListenable<PlanetTelemetry?> telemetry;
  final ValueListenable<SolarPosition> solarPosition;
  final double? latitude;
  final double? longitude;
  final bool hasGpsFix;
  final bool gpsLoading;
  final int? cloudCoverPercent;
  final WeatherCondition? weatherCondition;
  final Brightness brightness;
  final Color surface;
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    _prepareSize(size);
    final sky = telemetry.value;
    final sun = solarPosition.value;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width * 0.31, size.height * 0.39);
    final globe = _globeRect!;
    final phase = animation.value * math.pi * 2;
    final focus = recenter.value;
    final targetLatitude = latitude ?? _africaViewLatitude;
    final targetLongitude = longitude ?? _africaViewLongitude;
    final longitudeDelta = _wrapRadians(
      (targetLongitude - _africaViewLongitude) * _degreesToRadians,
    );
    _cameraLatitude =
        (_africaViewLatitude + (targetLatitude - _africaViewLatitude) * focus) *
        _degreesToRadians;
    _cameraLongitude = _wrapRadians(
      (_africaViewLongitude * _degreesToRadians) +
          longitudeDelta * focus +
          math.sin(phase) * _oscillationDegrees * _degreesToRadians * focus,
    );
    final cloudCover = _cloudCover;
    final moonAngle = phase;
    final moonOrbit = _moonPosition(center, radius, moonAngle);

    _starPaint.color = (brightness == Brightness.dark ? Colors.white : primary)
        .withValues(alpha: 0.48);
    canvas.drawPoints(ui.PointMode.points, _starPoints, _starPaint);
    _orbitPaint.color = primary.withValues(alpha: 0.24);
    canvas.drawOval(_orbitRectPrimary!, _orbitPaint);
    _orbitPaint.color = secondary.withValues(alpha: 0.15);
    canvas.drawOval(_orbitRectSecondary!, _orbitPaint);
    _drawMoonOrbit(canvas, center, radius);
    if (moonOrbit.$2 < 0) _drawMoon(canvas, moonOrbit.$1, sky);

    _globeShader ??= RadialGradient(
      center: const Alignment(-0.32, -0.38),
      radius: 1.05,
      colors: [Totem.lagune, primary, Totem.nuit],
      stops: const [0, 0.58, 1],
    ).createShader(globe);
    _globePaint.shader = _globeShader;
    canvas.drawCircle(center, radius, _globePaint);

    canvas.save();
    canvas.clipPath(_spherePath);
    final africa = _getAfricaPath(center, radius);
    _africaShadowPaint.color = Totem.nuit.withValues(alpha: 0.32);
    canvas.drawPath(_africaShadowPath, _africaShadowPaint);
    canvas.drawPath(africa, _africaPaint);
    _africaStrokePaint
      ..color = Totem.lagunePale.withValues(alpha: 0.82)
      ..strokeWidth = 1.3;
    canvas.drawPath(africa, _africaStrokePaint);
    _buildBeninPath(center, radius);
    canvas.drawPath(_beninPathCache, _beninPaint);
    canvas.drawPath(_beninPathCache, _beninStrokePaint);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    final sunVector = _solarScreenVector(sun);
    canvas.rotate(math.atan2(sunVector.dy, sunVector.dx));
    _shadePaint.shader = _shadeShader;
    canvas.drawRect(_shadeRect!, _shadePaint);
    canvas.restore();

    _buildTerminator(center, radius, sun);
    _terminatorGlowPaint.shader = _terminatorShader;
    _terminatorPaint.shader = _terminatorShader;
    canvas.drawPath(_terminatorPath, _terminatorGlowPaint);
    canvas.drawPath(_terminatorPath, _terminatorPaint);

    _longitudePaint.color = Colors.white.withValues(alpha: 0.24);
    for (final factor in [-0.58, -0.2, 0.2, 0.58]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: radius * (1 - factor.abs()),
          height: radius * 2,
        ),
        _longitudePaint,
      );
    }
    canvas.drawOval(
      Rect.fromCenter(center: center, width: radius * 2, height: radius * 0.72),
      _longitudePaint,
    );

    if (cloudCover > 0) {
      _cloudPaint.color = Colors.white.withValues(alpha: cloudCover * 0.16);
      canvas
        ..drawOval(
          Rect.fromCenter(
            center: center + Offset(-radius * 0.42, -radius * 0.34),
            width: radius * 0.92,
            height: radius * 0.18,
          ),
          _cloudPaint,
        )
        ..drawOval(
          Rect.fromCenter(
            center: center + Offset(radius * 0.38, radius * 0.16),
            width: radius * 0.78,
            height: radius * 0.15,
          ),
          _cloudPaint,
        )
        ..drawOval(
          Rect.fromCenter(
            center: center + Offset(-radius * 0.12, radius * 0.52),
            width: radius * 0.58,
            height: radius * 0.13,
          ),
          _cloudPaint,
        );
    }

    for (final city in _cities) {
      final illumination = sun.illumination(city.$1, city.$2);
      if (illumination >= 0) continue;
      final point = _project(city.$1, city.$2, center, radius);
      if (point != null) {
        _lightsPaint
          ..color = AppColors.neonAmbre.withValues(
            alpha: ((-illumination + 0.12) * (1 - cloudCover * 0.72)).clamp(
              0.15,
              0.88,
            ),
          )
          ..style = PaintingStyle.fill;
        canvas.drawCircle(point, 1.8, _lightsPaint);
      }
    }
    canvas.drawCircle(center, radius, _rimPaint);
    if (gpsLoading) {
      _drawSweepingMeridian(canvas, center, radius, animation.value);
    }
    canvas.restore();

    if (hasGpsFix) {
      final location = _project(latitude!, longitude!, center, radius);
      if (location != null) {
        _drawTotem(canvas, location, phase);
        _drawIntentions(canvas, location, phase);
      }
    }

    if (moonOrbit.$2 >= 0) _drawMoon(canvas, moonOrbit.$1, sky);
  }

  void _drawTotem(Canvas canvas, Offset location, double phase) {
    final mastHeight = 28 * totem.value;
    if (mastHeight > 0) {
      final top = location.translate(0, -mastHeight);
      _mastPaint.color = Totem.safran.withValues(
        alpha: 0.82 + math.sin(phase * 2) * 0.12,
      );
      canvas.drawLine(location, top, _mastPaint);
      canvas.drawCircle(top, 3.2, _mastTopPaint);
    }

    final pulse = 6 + math.sin(phase * 2) * 0.8;
    _locationHaloPaint.color = Totem.safran.withValues(alpha: 0.2);
    _locationPaint.color = Totem.safran;
    _locationCorePaint.color = surface;
    canvas.drawCircle(location, pulse + 4, _locationHaloPaint);
    canvas.drawCircle(location, pulse, _locationPaint);
    canvas.drawCircle(location, 2.4, _locationCorePaint);
  }

  void _drawIntentions(Canvas canvas, Offset totemPoint, double phase) {
    final lift = totemPoint.translate(0, -28 * totem.value);
    final spread = 25 + math.sin(phase) * 2;
    _intentionPath
      ..reset()
      ..moveTo(lift.dx, lift.dy)
      ..quadraticBezierTo(
        lift.dx - spread * 0.8,
        lift.dy - 30,
        lift.dx - spread,
        lift.dy - 12,
      );
    canvas.drawPath(_intentionPath, _intentionsPaint);
    _intentionPath
      ..reset()
      ..moveTo(lift.dx, lift.dy)
      ..quadraticBezierTo(
        lift.dx + spread * 0.8,
        lift.dy - 30,
        lift.dx + spread,
        lift.dy - 12,
      );
    canvas.drawPath(_intentionPath, _intentionsPaint);
    for (var wave = 1; wave <= 3; wave++) {
      _wavePaint.color = Totem.safran.withValues(
        alpha: 0.48 - wave * 0.1 + math.sin(phase + wave) * 0.04,
      );
      canvas.drawCircle(totemPoint, 10 + wave * 7, _wavePaint);
    }
  }

  void _drawMoonOrbit(Canvas canvas, Offset center, double radius) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.48);
    _orbitPaint
      ..color = Totem.lagunePale.withValues(alpha: 0.28)
      ..strokeWidth = 0.8;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: radius * 3.3,
        height: radius * 1.55,
      ),
      _orbitPaint,
    );
    canvas.restore();
  }

  (Offset, double) _moonPosition(Offset center, double radius, double phase) {
    final orbitX = math.cos(phase) * radius * 1.65;
    final orbitY = math.sin(phase) * radius * 0.78;
    const tilt = -0.48;
    final x = orbitX * math.cos(tilt) - orbitY * math.sin(tilt);
    final y = orbitX * math.sin(tilt) + orbitY * math.cos(tilt);
    return (center.translate(x, y), math.sin(phase));
  }

  void _drawMoon(Canvas canvas, Offset center, PlanetTelemetry? sky) {
    const moonRadius = 7.0;
    _moonPaint.color = Totem.sable;
    _moonShadowPaint.color = Totem.nuit;
    canvas.drawCircle(center, moonRadius, _moonPaint);
    final illumination = sky?.lunarIllumination ?? 0.65;
    final phase = sky?.lunarPhase ?? 0.25;
    final shadowOffset =
        (phase < 0.5 ? 1 : -1) * (1 - illumination) * moonRadius;
    canvas.drawCircle(
      center.translate(shadowOffset, 0),
      moonRadius,
      _moonShadowPaint,
    );
    _moonStrokePaint.color = Totem.lagunePale.withValues(alpha: 0.8);
    canvas.drawCircle(center, moonRadius, _moonStrokePaint);
  }

  void _drawSweepingMeridian(
    Canvas canvas,
    Offset center,
    double radius,
    double phase,
  ) {
    _meridianPath.reset();
    var started = false;
    final longitude = _wrapDegrees(
      _cameraLongitude / _degreesToRadians + 360 * phase,
    );
    for (var latitude = -88.0; latitude <= 88; latitude += 4) {
      final point = _project(latitude, longitude, center, radius);
      if (point == null) {
        started = false;
        continue;
      }
      if (started) {
        _meridianPath.lineTo(point.dx, point.dy);
      } else {
        _meridianPath.moveTo(point.dx, point.dy);
        started = true;
      }
    }
    canvas.drawPath(_meridianPath, _meridianPaint);
  }

  void _buildTerminator(Offset center, double radius, SolarPosition sun) {
    _terminatorPath.reset();
    final sunLat = sun.declination;
    final sunLon = sun.subsolarLongitude;
    final sunVector = _unitVector(sunLat, sunLon);
    final reference = sunVector.$3.abs() > 0.9
        ? (0.0, 1.0, 0.0)
        : (0.0, 0.0, 1.0);
    final first = _cross(sunVector, reference);
    final firstUnit = _normalizeVector(first);
    final secondUnit = _cross(sunVector, firstUnit);
    var started = false;
    for (var step = 0; step <= 120; step++) {
      final angle = step * math.pi / 60;
      final x =
          firstUnit.$1 * math.cos(angle) + secondUnit.$1 * math.sin(angle);
      final y =
          firstUnit.$2 * math.cos(angle) + secondUnit.$2 * math.sin(angle);
      final z =
          firstUnit.$3 * math.cos(angle) + secondUnit.$3 * math.sin(angle);
      final point = _project(
        math.asin(z.clamp(-1.0, 1.0)) / _degreesToRadians,
        math.atan2(y, x) / _degreesToRadians,
        center,
        radius,
      );
      if (point == null) {
        started = false;
        continue;
      }
      if (started) {
        _terminatorPath.lineTo(point.dx, point.dy);
      } else {
        _terminatorPath.moveTo(point.dx, point.dy);
        started = true;
      }
    }
  }

  (double, double, double) _unitVector(double latitude, double longitude) {
    final cosLatitude = math.cos(latitude);
    return (
      cosLatitude * math.cos(longitude),
      cosLatitude * math.sin(longitude),
      math.sin(latitude),
    );
  }

  (double, double, double) _cross(
    (double, double, double) a,
    (double, double, double) b,
  ) => (
    a.$2 * b.$3 - a.$3 * b.$2,
    a.$3 * b.$1 - a.$1 * b.$3,
    a.$1 * b.$2 - a.$2 * b.$1,
  );

  (double, double, double) _normalizeVector((double, double, double) vector) {
    final length = math.sqrt(
      vector.$1 * vector.$1 + vector.$2 * vector.$2 + vector.$3 * vector.$3,
    );
    return (vector.$1 / length, vector.$2 / length, vector.$3 / length);
  }

  double _wrapRadians(double value) =>
      (value + math.pi) % (2 * math.pi) - math.pi;

  double _wrapDegrees(double value) => (value + 180) % 360 - 180;

  void _prepareSize(Size size) {
    if (_preparedSize == size) return;
    _preparedSize = size;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width * 0.31, size.height * 0.39);
    _globeRect = Rect.fromCircle(center: center, radius: radius);
    _shadeRect = Rect.fromCircle(center: Offset.zero, radius: radius * 1.5);
    _orbitRectPrimary = Rect.fromCenter(
      center: center,
      width: radius * 3.05,
      height: radius * 1.22,
    );
    _orbitRectSecondary = Rect.fromCenter(
      center: center,
      width: radius * 2.45,
      height: radius * 1.72,
    );
    _spherePath
      ..reset()
      ..addOval(_globeRect!);
    _starPoints = List<Offset>.unmodifiable(
      List<Offset>.generate(
        45,
        (index) => Offset(
          size.width * ((index * 37) % 101) / 100,
          size.height * ((index * 61) % 97) / 96,
        ),
      ),
    );
    _globeShader = null;
    _shadeShader = null;
    _shadeShader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        Colors.black.withValues(
          alpha: brightness == Brightness.dark ? 0.64 : 0.42,
        ),
        Colors.black.withValues(
          alpha: brightness == Brightness.dark ? 0.4 : 0.22,
        ),
        Colors.transparent,
        Colors.transparent,
      ],
      stops: const [0, 0.38, 0.62, 1],
    ).createShader(_shadeRect!);
    _terminatorShader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Totem.safran, Totem.signalOrange],
    ).createShader(_globeRect!);
    _africaSizeKey = null;
  }

  Path _getAfricaPath(Offset center, double radius) {
    final currentLatitude =
        (_cameraLatitude / _degreesToRadians * 10).round() / 10;
    final currentLongitude =
        (_cameraLongitude / _degreesToRadians * 10).round() / 10;
    if (_africaSizeKey == _preparedSize &&
        _africaLatitudeKey == currentLatitude &&
        _africaLongitudeKey == currentLongitude &&
        _africaRadiusKey == radius) {
      return _africaPathCache;
    }

    _africaPathCache.reset();
    var started = false;
    var points = 0;
    for (final point in _africaCoast) {
      final projected = _project(point.$1, point.$2, center, radius);
      if (projected == null) {
        if (started && points >= 3) _africaPathCache.close();
        started = false;
        points = 0;
        continue;
      }
      if (started) {
        _africaPathCache.lineTo(projected.dx, projected.dy);
      } else {
        _africaPathCache.moveTo(projected.dx, projected.dy);
        started = true;
      }
      points++;
    }
    if (started && points >= 3) _africaPathCache.close();

    _africaSizeKey = _preparedSize;
    _africaLatitudeKey = currentLatitude;
    _africaLongitudeKey = currentLongitude;
    _africaRadiusKey = radius;
    _africaShadowPath
      ..reset()
      ..addPath(_africaPathCache, Offset(0, radius * 0.035));
    _africaPaint.color = Totem.palme.withValues(alpha: 0.28);
    return _africaPathCache;
  }

  void _buildBeninPath(Offset center, double radius) {
    _beninPathCache.reset();
    var started = false;
    for (final (latitude, longitude) in _beninBorder) {
      final point = _project(latitude, longitude, center, radius);
      if (point == null) {
        _beninPathCache.reset();
        return;
      }
      if (started) {
        _beninPathCache.lineTo(point.dx, point.dy);
      } else {
        _beninPathCache.moveTo(point.dx, point.dy);
        started = true;
      }
    }
    _beninPathCache.close();
  }

  Offset _solarScreenVector(SolarPosition sun) {
    final latitudeRadians = sun.declination;
    final longitudeDelta = sun.subsolarLongitude - _cameraLongitude;
    final x = math.cos(latitudeRadians) * math.sin(longitudeDelta);
    final y =
        math.cos(_cameraLatitude) * math.sin(latitudeRadians) -
        math.sin(_cameraLatitude) *
            math.cos(latitudeRadians) *
            math.cos(longitudeDelta);
    return Offset(x, -y);
  }

  double get _cloudCover {
    final reported = cloudCoverPercent;
    if (reported != null) return reported.clamp(0, 100) / 100;
    return switch (weatherCondition) {
      WeatherCondition.partlyCloudy => 0.4,
      WeatherCondition.cloudy => 0.82,
      WeatherCondition.rainy ||
      WeatherCondition.stormy ||
      WeatherCondition.foggy ||
      WeatherCondition.snowy => 0.92,
      _ => 0,
    };
  }

  Offset? _project(
    double pointLatitude,
    double pointLongitude,
    Offset center,
    double radius,
  ) {
    final latitudeRadians = pointLatitude * _degreesToRadians;
    final centerLatitudeRadians = _cameraLatitude;
    final deltaLongitude =
        pointLongitude * _degreesToRadians - _cameraLongitude;
    final x = math.cos(latitudeRadians) * math.sin(deltaLongitude);
    final y =
        math.cos(centerLatitudeRadians) * math.sin(latitudeRadians) -
        math.sin(centerLatitudeRadians) *
            math.cos(latitudeRadians) *
            math.cos(deltaLongitude);
    final visible =
        math.sin(centerLatitudeRadians) * math.sin(latitudeRadians) +
        math.cos(centerLatitudeRadians) *
            math.cos(latitudeRadians) *
            math.cos(deltaLongitude);
    if (visible < 0) return null;
    return Offset(center.dx + x * radius * 0.92, center.dy - y * radius * 0.92);
  }

  @override
  bool shouldRepaint(covariant _OrbitalScenePainter oldDelegate) =>
      animation != oldDelegate.animation ||
      recenter != oldDelegate.recenter ||
      totem != oldDelegate.totem ||
      telemetry != oldDelegate.telemetry ||
      solarPosition != oldDelegate.solarPosition ||
      latitude != oldDelegate.latitude ||
      longitude != oldDelegate.longitude ||
      hasGpsFix != oldDelegate.hasGpsFix ||
      gpsLoading != oldDelegate.gpsLoading ||
      cloudCoverPercent != oldDelegate.cloudCoverPercent ||
      weatherCondition != oldDelegate.weatherCondition ||
      brightness != oldDelegate.brightness ||
      surface != oldDelegate.surface ||
      primary != oldDelegate.primary ||
      secondary != oldDelegate.secondary;
}
