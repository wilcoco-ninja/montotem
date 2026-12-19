import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/adaptive_scaffold.dart';

const _destinations = [
  AdaptiveDestination(
    label: 'Accueil',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  AdaptiveDestination(
    label: 'Gains',
    icon: Icons.payments_outlined,
    selectedIcon: Icons.payments_rounded,
  ),
  AdaptiveDestination(
    label: 'Profil',
    icon: Icons.person_outline_rounded,
    selectedIcon: Icons.person_rounded,
  ),
];

void main() {
  testWidgets(
    'AdaptiveScaffold utilise une NavigationBar simple sur téléphone',
    (tester) async {
      tester.view
        ..physicalSize = const Size(360, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AdaptiveScaffold(
            destinations: _destinations,
            currentIndex: selected,
            onDestinationSelected: (index) => selected = index,
            body: const Text('Contenu Prestataire'),
          ),
        ),
      );

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Accueil'), findsOneWidget);
      expect(find.text('Gains'), findsOneWidget);
      expect(find.text('Profil'), findsOneWidget);

      await tester.tap(find.text('Gains'));
      expect(selected, 1);
    },
  );

  testWidgets('AdaptiveScaffold conserve un NavigationRail sur grand écran', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveScaffold(
          destinations: _destinations,
          currentIndex: 0,
          onDestinationSelected: (_) {},
          body: const Text('Contenu Prestataire'),
        ),
      ),
    );

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('MONTOTEM'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
