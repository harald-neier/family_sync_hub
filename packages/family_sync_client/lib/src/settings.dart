import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'client.dart';

class FamilySyncSettingsPage extends StatefulWidget {
  const FamilySyncSettingsPage({super.key, required this.client});
  final FamilySyncClient client;
  @override
  State<FamilySyncSettingsPage> createState() => _FamilySyncSettingsPageState();
}
class _FamilySyncSettingsPageState extends State<FamilySyncSettingsPage> {
  final name = TextEditingController();
  String status = 'Nicht gekoppelt';
  String apps = '';
  bool busy = true;
  FamilySyncClient get client => widget.client;
  @override
  void initState() { super.initState(); unawaited(load()); }
  @override
  void dispose() { name.dispose(); super.dispose(); }
  Future<void> load() async {
    try { await client.initialize(); if (client.isPaired) await check(); }
    catch (e) { status = '$e'; }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> check() async {
    final result = await client.check();
    status = 'Verbunden'; apps = result.apps;
  }
  Future<void> run(Future<void> Function() action) async {
    setState(() { busy = true; apps = ''; });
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
      status = 'Verbunden'; apps = result.apps;
    });
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Family Sync Client')), body: SafeArea(top: false, child: ListView(padding: const EdgeInsets.all(16), children: [
    Card(child: ListTile(title: Text(status), subtitle: Text(!client.isPaired ? 'Noch kein Hub' : 'Hub: ${client.host}'))),
    if (!client.isPaired) ...[TextField(controller: name, decoration: const InputDecoration(labelText: 'Gerätename')), FilledButton(onPressed: busy ? null : pair, child: const Text('QR-Code scannen'))],
    if (client.isPaired) ...[FilledButton(onPressed: busy ? null : () => run(check), child: const Text('Verbindung prüfen')), Text('App-Freigaben: ${apps.isEmpty ? 'Keine' : apps}'), OutlinedButton(onPressed: busy ? null : () => run(() async { await client.forget(); status = 'Nicht gekoppelt'; }), child: const Text('Kopplung lokal entfernen'))],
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
