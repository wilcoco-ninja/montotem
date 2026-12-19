import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/client_ui.dart';

void main() {
  testWidgets('ClientPageTitle affiche son titre et son widget de fin', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ClientPageTitle(
            'Activité',
            trailing: Icon(Icons.notifications_outlined),
          ),
        ),
      ),
    );

    expect(find.text('Activité'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
  });

  testWidgets('ClientCard conserve une action tapable accessible', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientCard(
            onTap: () => tapped = true,
            child: const Text('Carte action'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Carte action'));
    expect(tapped, isTrue);
  });

  testWidgets('ClientListRow expose son titre et sous-titre', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClientListRow(
            icon: Icons.receipt_long_outlined,
            title: 'Mes courses',
            subtitle: 'Zémidjan, cloboto et kloboto',
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.text('Mes courses'), findsOneWidget);
    expect(find.text('Zémidjan, cloboto et kloboto'), findsOneWidget);
  });

  testWidgets('ClientShell utilise une NavigationBar basse sur téléphone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ClientShell(
          index: selected,
          onSelect: (index) => selected = index,
          items: const [
            ClientNavItem(
              label: 'Accueil',
              icon: Icons.explore_outlined,
              selectedIcon: Icons.explore_rounded,
            ),
            ClientNavItem(
              label: 'Activité',
              icon: Icons.receipt_long_outlined,
              selectedIcon: Icons.receipt_long_rounded,
            ),
            ClientNavItem(
              label: 'Compte',
              icon: Icons.person_outline_rounded,
              selectedIcon: Icons.person_rounded,
            ),
          ],
          body: const Text('Contenu Client'),
        ),
      ),
    );

    expect(find.byKey(const Key('client_bottom_navigation')), findsOneWidget);
    expect(find.text('Accueil'), findsOneWidget);
    expect(find.text('Activité'), findsOneWidget);
    expect(find.text('Compte'), findsOneWidget);

    await tester.tap(find.text('Activité'));
    expect(selected, 1);
  });
}
