import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:family_sync_hub/main.dart';
void main() {
  testWidgets('Dashboard shows stopped hub', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('family_sync_hub/control'), (call) async => {'running': false, 'events': <String>[]});
    await tester.pumpWidget(const HubApp());
    await tester.pump();
    expect(find.text('Hub gestoppt'), findsOneWidget);
    expect(find.text('Hub starten'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
