import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'client.dart';

class FamilySyncSettingsPage extends StatefulWidget {
  const FamilySyncSettingsPage({super.key, required this.client, this.diagnostics = false});
  final FamilySyncClient client;
  final bool diagnostics;
  @override
  State<FamilySyncSettingsPage> createState() => _FamilySyncSettingsPageState();
}
class _FamilySyncSettingsPageState extends State<FamilySyncSettingsPage> {
  final name = TextEditingController();
  final scope = TextEditingController(text: 'shared');
  final record = TextEditingController(text: 'demo');
  final revision = TextEditingController(text: '0');
  final value = TextEditingController(text: 'Milch');
  String output = '';
  String status = 'Nicht gekoppelt';
  String apps = '';
  bool appsKnown = false;
  bool busy = true;
  FamilySyncClient get client => widget.client;
  @override
  void initState() { super.initState(); unawaited(load()); }
  @override
  void dispose() { name.dispose(); scope.dispose(); record.dispose(); revision.dispose(); value.dispose(); super.dispose(); }
  Future<void> load() async {
    try { await client.initialize(); if (client.isPaired) await check(); }
    catch (e) { status = '$e'; }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> check() async {
    final result = await client.check();
    status = 'Verbunden'; apps = result.apps; appsKnown = true;
  }
  Future<void> run(Future<void> Function() action) async {
    setState(() { busy = true; status = 'Anfrage läuft …'; output = ''; });
    try { await action(); } catch (e) { status = 'Fehler: $e'; }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> pair() async {
    final deviceName = name.text.trim();
    if (deviceName.isEmpty || deviceName.length > 80) { setState(() => status = 'Bitte Gerätenamen eingeben (max. 80 Zeichen).'); return; }
    final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
    if (raw == null || !mounted) return;
    await run(() async {
      final result = await client.pair(raw, deviceName);
      status = 'Verbunden'; apps = result.apps; appsKnown = true;
    });
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Family Sync Client')), body: SafeArea(top: false, child: ListView(padding: const EdgeInsets.all(16), children: [
    Card(child: ListTile(title: Text(status), subtitle: Text(!client.isPaired ? 'Noch kein Hub' : 'Hub: ${client.host}'))),
    if (!client.isPaired) ...[TextField(controller: name, decoration: const InputDecoration(labelText: 'Gerätename')), FilledButton(onPressed: busy ? null : pair, child: const Text('QR-Code scannen'))],
    if (client.isPaired) ...[FilledButton(onPressed: busy ? null : () => run(check), child: const Text('Verbindung prüfen')), Text('App-Freigaben (zuletzt geprüft): ${!appsKnown ? 'Noch nicht geprüft' : (apps.isEmpty ? 'Keine' : apps)}'), OutlinedButton(onPressed: busy ? null : () => run(() async { await client.forget(); status = 'Nicht gekoppelt'; apps = ''; appsKnown = false; }), child: const Text('Kopplung lokal entfernen'))],
    if (widget.diagnostics && client.isPaired) ...[
      const Text('Datenbank-Test (kuehlschrank)'),
      TextField(controller: scope, decoration: const InputDecoration(labelText: 'Scope-ID')),
      TextField(controller: record, decoration: const InputDecoration(labelText: 'Datensatz-ID')),
      TextField(controller: revision, decoration: const InputDecoration(labelText: 'Basisrevision'), keyboardType: TextInputType.number),
      TextField(controller: value, decoration: const InputDecoration(labelText: 'Testwert')),
      OutlinedButton(onPressed: busy ? null : () => run(() async { output = '${await client.readScope(scope.text.trim())}'; status = 'Datensätze erfolgreich gelesen'; }), child: const Text('Datensätze lesen')),
      OutlinedButton(onPressed: busy ? null : () => run(() async { final r = await client.writeRecord(scope.text.trim(), {'collection':'test','recordId':record.text.trim(),'baseRevision':int.parse(revision.text),'payload':{'value':value.text}}); output = '$r'; if (mounted) revision.text = '${r['revision']}'; status = 'Datensatz erfolgreich geschrieben'; }), child: const Text('Datensatz schreiben')),
      SelectableText(output),
    ],
    if (busy) const LinearProgressIndicator(),
  ])));
}
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}
class _ScanPageState extends State<ScanPage> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Hub-QR-Code scannen')), body: SafeArea(child: MobileScanner(onDetect: (capture) { if (done || capture.barcodes.isEmpty) return; final raw = capture.barcodes.first.rawValue; if (raw == null) return; done = true; Navigator.pop(context, raw); })));
}
