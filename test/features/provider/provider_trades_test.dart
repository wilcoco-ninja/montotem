import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/core/theme/totem_icons.dart';
import 'package:montotem/features/provider/domain/provider_trades.dart';
import 'package:montotem/features/provider/presentation/widgets/metier_icon.dart';

void main() {
  group('kTotemsMetier — pictogrammes dédiés par métier', () {
    test(
      'les trois libellés transport serveur sont couverts, à l’identique',
      () {
        // Libellés EXACTS utilisés côté serveur (provider_kind) : intouchés.
        expect(kMetiersTransport, contains('Zémidjan'));
        expect(kMetiersTransport, contains('Tricycle Passagers'));
        expect(kMetiersTransport, contains('Tricycle Fret'));

        expect(kTotemsMetier['Zémidjan'], TotemGlyph.zemidjan);
        expect(kTotemsMetier['Tricycle Passagers'], TotemGlyph.clobotoPassager);
        expect(kTotemsMetier['Tricycle Fret'], TotemGlyph.klobotoColis);
      },
    );

    test('toutes les clés sont des métiers existants', () {
      for (final metier in kTotemsMetier.keys) {
        expect(kTousMetiers, contains(metier), reason: metier);
      }
    });

    test('kIconesMetier reste la source de repli (non cassé)', () {
      expect(kIconesMetier['Zémidjan'], Icons.two_wheeler_rounded);
      expect(
        kIconesMetier['Tricycle Passagers'],
        Icons.electric_rickshaw_rounded,
      );
      expect(kIconesMetier['Tricycle Fret'], Icons.local_shipping_rounded);
    });
  });

  group('MetierIcon', () {
    testWidgets('rend un pictogramme Totem pour un métier couvert', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: MetierIcon('Zémidjan', size: 24)),
        ),
      );
      expect(find.byType(TotemIcon), findsOneWidget);
    });

    testWidgets('retombe sur l’icône Material pour un métier sans totem', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: MetierIcon('Tôlier-Peintre', size: 24)),
        ),
      );
      expect(find.byType(TotemIcon), findsNothing);
      expect(find.byIcon(kIconesMetier['Tôlier-Peintre']!), findsOneWidget);
    });
  });
}
