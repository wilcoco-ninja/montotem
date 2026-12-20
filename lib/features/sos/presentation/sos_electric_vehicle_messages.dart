import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/localization/app_localizations.dart';

class SosElectricVehicleMessages extends StatelessWidget {
  const SosElectricVehicleMessages({
    super.key,
    required this.vehicleCode,
    required this.resultCount,
    required this.hasSearchError,
    this.showSectorContactsWarning = false,
  });

  static const Set<String> electricVehicleCodes = {
    'E_MOTO',
    'E_SCOOTER',
    'E_CAR',
  };

  final String? vehicleCode;
  final int resultCount;
  final bool hasSearchError;
  final bool showSectorContactsWarning;

  @override
  Widget build(BuildContext context) {
    final isElectric = electricVehicleCodes.contains(
      vehicleCode?.trim().toUpperCase(),
    );
    if (!isElectric) return const Column(children: []);

    final messages = <String>[
      if (resultCount == 0 && !hasSearchError)
        context.tr('sosElectricNoTechnician'),
      if (showSectorContactsWarning) context.tr('sosElectricContactsWarning'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final message in messages)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: message,
              child: ExcludeSemantics(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
