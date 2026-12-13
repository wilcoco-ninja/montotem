import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

@immutable
class StartupProgress {
  const StartupProgress({required this.progress, required this.message});

  final double progress;
  final String message;
}

class BootstrapTask {
  const BootstrapTask({required this.name, required this.run});

  final String name;
  final Future<void> Function() run;
}

typedef StartupShellBuilder = Widget Function(
  ValueListenable<StartupProgress> status,
  Widget? destination,
  bool showOfflineBanner,
);
