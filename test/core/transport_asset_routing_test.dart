import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:montotem/core/theme/totem_assets.dart';
import 'package:montotem/core/widgets/metier_icon.dart';
import 'package:montotem/core/widgets/metier_or_transport_icon.dart';
import 'package:montotem/core/widgets/totem_asset_image.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';

const _transportAssets = <String, String>{
  'Zémidjan': 'assets/images/transport/zemidjan.png',
  'Tricycle Passagers': 'assets/images/transport/cloboto.png',
  'Tricycle Fret': 'assets/images/transport/kloboto.png',
};

void main() {
  testWidgets(
    'les PNG transport se chargent avec sémantique à 360 dp et texte 1.3',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final label in _transportAssets.keys)
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TransportAssetImage(
                                label: label,
                                semanticLabel: label,
                                size: 28,
                                assetKey: ValueKey('transport_$label'),
                              ),
                              Text(label),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widgetList<TotemAssetImage>(find.byType(TotemAssetImage))
              .map((image) => image.assetPath)
              .toList(),
          _transportAssets.values.toList(),
        );
        for (final label in _transportAssets.keys) {
          final image = find.byKey(ValueKey('transport_$label'));
          final semanticsWidget = tester.widget<Semantics>(
            find.descendant(of: image, matching: find.byType(Semantics)).first,
          );
          expect(semanticsWidget.properties.label, label);
          expect(semanticsWidget.properties.image, isTrue);
        }
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('un code transport inconnu conserve un fallback sémantique', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TransportAssetImage(
              code: 'UNKNOWN',
              semanticLabel: 'Type de conduite',
              size: 28,
            ),
          ),
        ),
      );

      expect(find.byType(TotemAssetImage), findsNothing);
      expect(find.byIcon(Icons.directions_transit_rounded), findsOneWidget);
      expect(find.bySemanticsLabel('Type de conduite'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'les écrans à rendu historique gardent leur icône transport et les métiers leur PNG',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  MetierOrTransportIcon(
                    'Zémidjan',
                    transportFallbackIcon: Icons.build_outlined,
                  ),
                  MetierOrTransportIcon(
                    'Tricycle Passagers',
                    transportFallbackIcon: Icons.build_rounded,
                  ),
                  MetierOrTransportIcon(
                    'Mécanicien',
                    transportFallbackIcon: Icons.build_rounded,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.build_outlined), findsOneWidget);
        expect(find.byIcon(Icons.build_rounded), findsOneWidget);
        expect(
          tester
              .widgetList<TotemAssetImage>(find.byType(TotemAssetImage))
              .map((image) => image.assetPath),
          [TotemMetierAsset.mecanicien.path],
        );
        expect(find.bySemanticsLabel('Zémidjan'), findsOneWidget);
        expect(find.bySemanticsLabel('Tricycle Passagers'), findsOneWidget);
        expect(find.bySemanticsLabel('Mécanicien'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('MetierIcon garde son pictogramme de repli pour un transport', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MetierIcon('Zémidjan'))),
    );

    expect(find.byType(TotemAssetImage), findsNothing);
    expect(find.byIcon(Icons.build_outlined), findsOneWidget);
    expect(find.bySemanticsLabel('Zémidjan'), findsOneWidget);
  });
}
