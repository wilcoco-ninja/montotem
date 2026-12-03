// test/features/map/commande_vocale_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/features/map/domain/commande_vocale.dart';

void main() {
  group('interpreterVocal — routage des commandes vocales de l\'accueil', () {
    test('zémidjan (avec ou sans accent)', () {
      expect(interpreterVocal('Zémidjan vers Dantokpa'), IntentVocal.zemidjan);
      expect(
        interpreterVocal('un zem pour aller au travail'),
        IntentVocal.zemidjan,
      );
    });

    test('cloboto (passagers)', () {
      expect(
        interpreterVocal('cloboto pour trois personnes'),
        IntentVocal.cloboto,
      );
      expect(interpreterVocal('je cherche un clobot'), IntentVocal.cloboto);
    });

    test('kloboto, colis, livraison, marchandise, fret', () {
      expect(interpreterVocal('kloboto pour un colis'), IntentVocal.kloboto);
      expect(
        interpreterVocal('livraison de marchandises'),
        IntentVocal.kloboto,
      );
      expect(
        interpreterVocal('livrer ce colis à Cotonou'),
        IntentVocal.kloboto,
      );
      expect(interpreterVocal('transport de fret'), IntentVocal.kloboto);
    });

    test('panne, dépannage, SOS, remorquage (accents compris)', () {
      expect(interpreterVocal('dépannage moteur'), IntentVocal.depannage);
      expect(interpreterVocal('ma moto est en panne'), IntentVocal.depannage);
      expect(
        interpreterVocal('SOS je suis en panne sèche'),
        IntentVocal.depannage,
      );
      expect(
        interpreterVocal('j\'ai besoin d\'un remorquage'),
        IntentVocal.depannage,
      );
      expect(interpreterVocal('réparation de voiture'), IntentVocal.depannage);
    });

    test('urgence, police, hôpital, ambulance', () {
      expect(interpreterVocal('urgence !'), IntentVocal.urgence);
      expect(interpreterVocal('appelez la police'), IntentVocal.urgence);
      expect(interpreterVocal('hôpital le plus proche'), IntentVocal.urgence);
      expect(interpreterVocal('une ambulance vite'), IntentVocal.urgence);
    });

    test('l\'urgence prime sur les autres mots-clés', () {
      expect(interpreterVocal('urgence panne de freins'), IntentVocal.urgence);
      expect(interpreterVocal('sos urgence'), IntentVocal.urgence);
    });

    test('aucun mot-clé reconnu : recherche classique', () {
      expect(interpreterVocal('bonjour'), IntentVocal.recherche);
      expect(interpreterVocal(''), IntentVocal.recherche);
      expect(interpreterVocal('aller à Abomey'), IntentVocal.recherche);
    });
  });

  group('sansAccents', () {
    test('retire les accents courants du français', () {
      expect(sansAccents('dépannage éclair'), 'depannage eclair');
      expect(sansAccents('hôpital'), 'hopital');
      expect(sansAccents('œuf à côté'), 'oeuf a cote');
    });

    test('laisse le reste intact', () {
      expect(sansAccents('zemidjan 123'), 'zemidjan 123');
    });
  });
}
