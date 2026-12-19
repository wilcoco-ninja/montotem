import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/app_ui.dart';

void main() {
  testWidgets('ErrorState exposes a retry target of at least 48 dp', (
    tester,
  ) async {
    var retryCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorState(
            message: 'Chargement impossible.',
            onRetry: () => retryCount++,
          ),
        ),
      ),
    );

    final retryButton = find.widgetWithText(FilledButton, 'Réessayer');
    expect(retryButton, findsOneWidget);
    expect(tester.getSize(retryButton).height, greaterThanOrEqualTo(48));

    await tester.tap(retryButton);
    expect(retryCount, 1);
  });
}
