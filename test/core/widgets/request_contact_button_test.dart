import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/services/request_contact_service.dart';
import 'package:montotem/core/widgets/request_contact_button.dart';

void main() {
  testWidgets('a pending request only explains the contact rule', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RequestContactButton(
            type: RequestContactType.mission,
            requestId: 'mission-1',
            accepted: false,
          ),
        ),
      ),
    );

    expect(
      find.text('Le numéro est communiqué après l’acceptation.'),
      findsOneWidget,
    );
    expect(find.text('Appeler'), findsNothing);
  });

  testWidgets('an accepted request offers the protected call action', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RequestContactButton(
            type: RequestContactType.course,
            requestId: 'ride-1',
            accepted: true,
          ),
        ),
      ),
    );

    expect(find.text('Appeler'), findsOneWidget);
    expect(
      find.text('Le numéro est communiqué après l’acceptation.'),
      findsNothing,
    );
  });
}
