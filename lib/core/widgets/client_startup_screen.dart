import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/bootstrap/bootstrap_contracts.dart';
import 'package:montotem/core/theme/app_colors.dart';
import 'package:montotem/core/theme/app_theme.dart';
import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/theme/totem_palette.dart';

class ClientStartupScreen extends StatefulWidget {
  const ClientStartupScreen({
    super.key,
    required this.status,
    this.destination,
    this.showOfflineBanner = false,
  });

  final ValueListenable<StartupProgress> status;
  final Widget? destination;
  final bool showOfflineBanner;

  @override
  State<ClientStartupScreen> createState() => _ClientStartupScreenState();
}

class _ClientStartupScreenState extends State<ClientStartupScreen> {
  static const _transition = Duration(milliseconds: 250);
  static const _offlineBannerDuration = Duration(seconds: 4);

  Timer? _offlineBannerTimer;
  bool _offlineBannerVisible = false;

  @override
  void initState() {
    super.initState();
    if (widget.destination != null && widget.showOfflineBanner) {
      _showOfflineBanner();
    }
  }

  @override
  void didUpdateWidget(covariant ClientStartupScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.destination != null && widget.showOfflineBanner) {
      if (oldWidget.destination == null || !oldWidget.showOfflineBanner) {
        _showOfflineBanner();
      }
    } else {
      _offlineBannerTimer?.cancel();
      _offlineBannerVisible = false;
    }
  }

  void _showOfflineBanner() {
    _offlineBannerTimer?.cancel();
    _offlineBannerVisible = true;
    _offlineBannerTimer = Timer(_offlineBannerDuration, () {
      if (mounted) setState(() => _offlineBannerVisible = false);
    });
  }

  @override
  void dispose() {
    _offlineBannerTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final transition = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _transition;
    final destination = widget.destination;

    return MaterialApp(
      title: 'MonTotem',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('fr'), Locale('en')],
      theme: AppTheme.darkTheme,
      home: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: transition,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) =>
                FadeTransition(opacity: animation, child: child),
            child: KeyedSubtree(
              key: ValueKey(destination == null ? 'splash' : 'home'),
              child: destination ?? _ClientSplash(status: widget.status),
            ),
          ),
          if (destination != null && widget.showOfflineBanner)
            _StartupOfflineBanner(
              visible: _offlineBannerVisible,
              duration: transition,
            ),
        ],
      ),
    );
  }
}

class _ClientSplash extends StatelessWidget {
  const _ClientSplash({required this.status});

  final ValueListenable<StartupProgress> status;

  @override
  Widget build(BuildContext context) {
    final transition = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 250);

    return ValueListenableBuilder<StartupProgress>(
      valueListenable: status,
      builder: (context, current, _) {
        final progress = current.progress.clamp(0.0, 1.0).toDouble();

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [AppColors.splashStart, AppColors.splashEnd],
              ),
            ),
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned(
                    top: -110,
                    right: -90,
                    child: _Halo(
                      diameter: 280,
                      color: Totem.lagunePale.withValues(alpha: 0.12),
                    ),
                  ),
                  Positioned(
                    bottom: -150,
                    left: -100,
                    child: _Halo(
                      diameter: 340,
                      color: Totem.safran.withValues(alpha: 0.08),
                    ),
                  ),
                  SafeArea(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 32,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: Container(
                                  width: 116,
                                  height: 116,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(32),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.20,
                                      ),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Totem.nuit.withValues(
                                          alpha: 0.22,
                                        ),
                                        blurRadius: 30,
                                        offset: const Offset(0, 12),
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Image.asset(
                                    TotemAssets.logo,
                                    width: 100,
                                    height: 88,
                                    fit: BoxFit.contain,
                                    semanticLabel: 'Logo MonTotem',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 28),
                              const Text(
                                'MonTotem',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.8,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'La carte vivante du Bénin',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.splashSubtitle,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 48),
                              Semantics(
                                label: 'Progression du démarrage',
                                value: '${(progress * 100).round()} %',
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: progress,
                                    minHeight: 6,
                                    backgroundColor: Colors.white.withValues(
                                      alpha: 0.22,
                                    ),
                                    color: AppColors.brandYellow,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 18),
                              AnimatedSwitcher(
                                duration: transition,
                                switchInCurve: Curves.easeOut,
                                switchOutCurve: Curves.easeIn,
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                      opacity: animation,
                                      child: SlideTransition(
                                        position: Tween<Offset>(
                                          begin: const Offset(0, 0.12),
                                          end: Offset.zero,
                                        ).animate(animation),
                                        child: child,
                                      ),
                                    ),
                                child: Semantics(
                                  key: ValueKey(current.message),
                                  liveRegion: true,
                                  child: Text(
                                    current.message,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Halo extends StatelessWidget {
  const _Halo({required this.diameter, required this.color});

  final double diameter;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: diameter,
    height: diameter,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}

class _StartupOfflineBanner extends StatelessWidget {
  const _StartupOfflineBanner({required this.visible, required this.duration});

  final bool visible;
  final Duration duration;

  @override
  Widget build(BuildContext context) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: IgnorePointer(
          ignoring: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: AnimatedSlide(
              offset: visible ? Offset.zero : const Offset(0, -0.2),
              duration: duration,
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: duration,
                child: Material(
                  color: AppColors.navy,
                  elevation: 8,
                  borderRadius: BorderRadius.circular(16),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    child: Row(
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          color: AppColors.brandYellow,
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Mode hors-ligne actif • Données locales',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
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
    ),
  );
}
