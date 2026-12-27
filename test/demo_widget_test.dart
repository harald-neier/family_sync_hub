
import 'package:family_sync_hub/demo_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Demo is explicit and can switch between English and German', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    await tester.pumpWidget(const MaterialApp(home: DemoPage()));
    expect(find.text('Demo mode'), findsOneWidget);
    expect(find.text('Start demo'), findsOneWidget);
    await tester.tap(find.text('DE'));
    await tester.pump();
    expect(find.text('Demo-Modus'), findsOneWidget);
    expect(find.text('Demo starten'), findsOneWidget);
  });
}
