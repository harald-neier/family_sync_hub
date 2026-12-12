import 'package:family_sync_client/family_sync_client.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const ClientApp());
class ClientApp extends StatelessWidget {
  const ClientApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Family Sync Client',
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    home: FamilySyncSettingsPage(client: FamilySyncClient(appId: 'kuehlschrank', legacyStorage: true), diagnostics: true),
  );
}
