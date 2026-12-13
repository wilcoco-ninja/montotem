import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:montotem/core/theme/totem_palette.dart';
import 'package:montotem/features/admin/presentation/widgets/admin_style.dart';

/// Conformité de la palette console admin « Mission Control » :
/// les couleurs sémantiques de marque pointent sur les sources uniques
/// de [Totem], et le rouge d'urgence SOS reste exclu de la palette.
void main() {
  group('AdminStyle — sources de marque (Mission Control)', () {
    test('live/warn/info pointent sur Totem (sources uniques)', () {
      expect(AdminStyle.live, Totem.palme);
      expect(AdminStyle.warn, Totem.safran);
      expect(AdminStyle.info, Totem.lagunePale);
    });

    test("le rouge d'urgence SOS ne fait pas partie de la palette console", () {
      expect(AdminStyle.danger, isNot(Totem.urgence));
      expect(AdminStyle.danger, isNot(Totem.urgenceProfond));
      expect(AdminStyle.danger, isNot(Totem.urgenceClair));
    });

    test('structure console : fonds et encres admin bureau (sombre)', () {
      expect(AdminStyle.bg, const Color(0xFF0B1220));
      expect(AdminStyle.surface, const Color(0xFF111A2E));
      expect(AdminStyle.ink, const Color(0xFFE9EEF4));
    });
  });
}
