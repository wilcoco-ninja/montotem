import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/localization/app_localizations.dart';
import 'package:montotem/features/map/presentation/widgets/map_status_banner.dart';

void main() {
  testWidgets('une erreur de carte expose une action Réessayer', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      AppLocalizationsScope(
        locale: const Locale('fr'),
        child: MaterialApp(
          home: Scaffold(
            body: MapStatusBanner(
              message: 'Chargement impossible',
              isError: true,
              onRetry: () => retries++,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Chargement impossible'), findsOneWidget);
    await tester.tap(find.text('Réessayer'));
    expect(retries, 1);
  });

  testWidgets('une liste vide ne ressemble pas à une erreur', (tester) async {
    await tester.pumpWidget(
      const AppLocalizationsScope(
        locale: Locale('fr'),
        child: MaterialApp(
          home: Scaffold(
            body: MapStatusBanner(
              message: 'Aucun prestataire trouvé',
              isError: false,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Aucun prestataire trouvé'), findsOneWidget);
    expect(find.text('Réessayer'), findsNothing);
  });
}
