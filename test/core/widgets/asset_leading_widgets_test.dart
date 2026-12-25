import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/app_text_field.dart';
import 'package:montotem/core/widgets/auth_layout.dart';
import 'package:montotem/core/widgets/transport_asset_image.dart';

void main() {
  testWidgets('AppTextField affiche un widget de préfixe personnalisé', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppTextField(label: 'Tarif', leadingWidget: Text('Asset')),
        ),
      ),
    );

    expect(find.text('Asset'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AuthInfoBanner accepte un widget d’icône personnalisé', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AuthInfoBanner(
            title: 'Transport',
            message: 'Courses disponibles',
            iconWidget: Text('Asset'),
          ),
        ),
      ),
    );

    expect(find.text('Asset'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('le groupe transport rend uniquement les trois assets connus', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TransportAssetGroupIcon(semanticLabel: 'Courses')),
      ),
    );

    expect(find.byType(TransportAssetImage), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}
