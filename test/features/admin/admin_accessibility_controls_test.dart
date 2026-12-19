import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/features/admin/presentation/widgets/admin_style.dart';

void main() {
  testWidgets(
    'marqueur admin de production mesure 48 dp et expose son action',
    (tester) async {
      var appels = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: McAccessibleMarker(
                label: 'Prestataire, disponible',
                onTap: () => appels++,
                child: const Icon(Icons.build_rounded, size: 20),
              ),
            ),
          ),
        ),
      );

      final marker = find.byType(McAccessibleMarker);
      final size = tester.getSize(marker);
      expect(size.width, 48);
      expect(size.height, 48);
      expect(find.bySemanticsLabel('Prestataire, disponible'), findsOneWidget);

      await tester.tap(marker);
      expect(appels, 1);
    },
  );

  testWidgets('Retry admin de production mesure au moins 48 dp', (
    tester,
  ) async {
    var appels = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: McErrorPanel(
              title: 'LIAISON PERDUE',
              message: 'Impossible de charger.',
              onRetry: () => appels++,
            ),
          ),
        ),
      ),
    );

    final retry = find.widgetWithText(FilledButton, 'RETRY LINK');
    expect(retry, findsOneWidget);
    final size = tester.getSize(retry);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    await tester.tap(retry);
    expect(appels, 1);
  });
}
