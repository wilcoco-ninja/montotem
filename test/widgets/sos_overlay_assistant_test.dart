import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:montotem/core/widgets/sos_button.dart';

void main() {
  testWidgets('overlay SOS absent on the map assistant route', (tester) async {
    final routerListenable = ValueNotifier<int>(0);
    addTearDown(routerListenable.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SosOverlay(
          routerListenable: routerListenable,
          currentPath: () => '/assistant',
          onSos: () {},
          child: const Scaffold(),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('sos_floating_button')), findsNothing);
  });
}
