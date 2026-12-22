import 'package:flutter_test/flutter_test.dart';

import 'package:montotem/features/emergency/domain/emergency_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('les secours locaux du Bénin restent disponibles sans réseau', () {
    const benin = CountryNumbers(
      code: 'BJ',
      nom: 'Bénin',
      police: '117',
      fire: '118',
      ambulance: '112',
      general: '112',
      confiance: Confiance.officiel,
    );

    expect(benin.numero(ServiceKind.police), '117');
    expect(benin.numero(ServiceKind.fire), '118');
    expect(benin.numero(ServiceKind.ambulance), '112');
  });

  test('le fallback international reste joignable', () {
    expect(CountryNumbers.universel.numero(ServiceKind.police), '112');
    expect(CountryNumbers.universel.numero(ServiceKind.fire), '112');
    expect(CountryNumbers.universel.numero(ServiceKind.ambulance), '112');
  });
}
