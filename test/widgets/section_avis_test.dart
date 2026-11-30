import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/rides/presentation/widgets/section_avis.dart';

void main() {
  testWidgets('affiche le formulaire complet, 5 étoiles par défaut', (
    tester,
  ) async {
    var passe = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SectionAvis(
              titre: 'Notez votre conducteur',
              sousTitre: 'Ton avis aide les prochains clients.',
              labelCommentaire: 'Commentaire',
              onEnvoyer: (_, _) async => 10,
              onPasse: () => passe = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Notez votre conducteur'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(5));
    expect(find.byIcon(Icons.star_border_rounded), findsNothing);
    expect(find.text('Envoyer mon avis'), findsOneWidget);
    expect(find.text('Passer'), findsOneWidget);
    expect(passe, isFalse);
  });

  testWidgets('sélectionne les étoiles au toucher', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SectionAvis(
              titre: 'T',
              sousTitre: 'S',
              labelCommentaire: 'C',
              onEnvoyer: (_, _) async => 10,
              onPasse: () {},
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('2 étoiles'));
    await tester.pump();

    expect(find.byIcon(Icons.star_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.star_border_rounded), findsNWidgets(3));
  });

  testWidgets('envoie étoiles + commentaire plafonné à 500, puis confirme', (
    tester,
  ) async {
    int? etoilesRecues;
    String? commentaireRecu;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SectionAvis(
              titre: 'T',
              sousTitre: 'S',
              labelCommentaire: 'C',
              onEnvoyer: (etoiles, commentaire) async {
                etoilesRecues = etoiles;
                commentaireRecu = commentaire;
                return 15;
              },
              onPasse: () {},
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'x' * 600);
    await tester.pump();

    expect(find.text('x' * 500), findsOneWidget);

    await tester.tap(find.byTooltip('4 étoiles'));
    await tester.tap(find.text('Envoyer mon avis'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(etoilesRecues, 4);
    expect(commentaireRecu, 'x' * 500);
    expect(find.text("Merci ! +15 points d'étoiles"), findsOneWidget);
    expect(find.text('Envoyer mon avis'), findsNothing);
  });

  testWidgets('un envoi en échec garde le formulaire affiché', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SectionAvis(
              titre: 'T',
              sousTitre: 'S',
              labelCommentaire: 'C',
              onEnvoyer: (_, _) async => -1,
              onPasse: () {},
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Envoyer mon avis'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('Merci !'), findsNothing);
    expect(find.text('Envoyer mon avis'), findsOneWidget);
  });

  testWidgets('« Passer » notifie l’appelant sans envoyer d’avis', (
    tester,
  ) async {
    var envoye = false;
    var passe = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SectionAvis(
              titre: 'T',
              sousTitre: 'S',
              labelCommentaire: 'C',
              onEnvoyer: (_, _) async {
                envoye = true;
                return 10;
              },
              onPasse: () => passe = true,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Passer'));
    await tester.pump();

    expect(passe, isTrue);
    expect(envoye, isFalse);
    expect(find.textContaining('Merci !'), findsNothing);
  });
}
