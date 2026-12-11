import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nsd/nsd.dart' as nsd;

void main() => runApp(const ClientApp());
class ClientApp extends StatelessWidget {
  const ClientApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(debugShowCheckedModeBanner: false, title: 'Family Sync Client', theme: ThemeData(colorSchemeSeed: Colors.teal), home: const ClientHome());
}
class ClientHome extends StatefulWidget {
  const ClientHome({super.key});
  @override
  State<ClientHome> createState() => _ClientHomeState();
}
class _ClientHomeState extends State<ClientHome> {
  final storage = const FlutterSecureStorage();
  final name = TextEditingController();
  Map<String, dynamic>? config;
  String status = 'Nicht gekoppelt';
  String apps = '';
  bool busy = true;
  @override
  void initState() { super.initState(); unawaited(load()); }
  @override
  void dispose() { name.dispose(); super.dispose(); }
  Future<void> load() async {
    try { final saved = await storage.read(key: 'hub'); if (saved != null) { config = Map<String,dynamic>.from(jsonDecode(saved) as Map); await check(); } }
    catch (e) { status = '$e'; }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<Map<String,dynamic>> request(Map<String,dynamic> c, String path, {Map<String,dynamic>? body, String? host, int? port}) async {
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false));
    client.connectionTimeout = const Duration(seconds: 4);
    client.badCertificateCallback = (cert, _, _) => sha256.convert(cert.der).toString() == c['pin'];
    try {
      final uri = Uri(scheme: 'https', host: host ?? c['host'] as String, port: port ?? c['port'] as int, path: path);
      final req = await client.openUrl(body == null ? 'GET' : 'POST', uri).timeout(const Duration(seconds: 5));
      req.followRedirects = false;
      if (c['token'] != null) req.headers.set('Authorization', 'Bearer ${c['token']}');
      if (body != null) { final bytes = utf8.encode(jsonEncode(body)); req.headers.contentType = ContentType.json; req.contentLength = bytes.length; req.add(bytes); }
      final response = await req.close().timeout(const Duration(seconds: 5));
      final text = await utf8.decoder.bind(response).join().timeout(const Duration(seconds: 5));
      if (response.statusCode != (body == null ? 200 : 201)) throw HttpException('HTTP ${response.statusCode}');
      return Map<String,dynamic>.from(jsonDecode(text) as Map);
    } finally { client.close(force: true); }
  }
  Future<void> check() async {
    final c = config; if (c == null) return;
    Future<void> verify({String? host, int? port}) async {
      final r = await request(c, '/api/v1/device', host: host, port: port);
      if (r['hubId'] != c['hubId'] || r['id'] != c['id']) throw StateError('Falsche Hub-Identität');
      if (host != null) { c['host'] = host; c['port'] = port; await storage.write(key: 'hub', value: jsonEncode(c)); }
      status = 'Verbunden'; apps = '${r['apps'] ?? ''}';
    }
    try { await verify(); return; } catch (_) { }
    final discovery = await nsd.startDiscovery('_familysync._tcp', ipLookupType: nsd.IpLookupType.v4);
    try {
      await Future<void>.delayed(const Duration(seconds: 4));
      for (final service in discovery.services) {
        for (final address in service.addresses ?? <InternetAddress>[]) {
          try { await verify(host: address.address, port: service.port ?? 8765); return; } catch (_) { }
        }
      }
      throw StateError('Hub nicht erreichbar oder Freigabe widerrufen');
    } finally { await nsd.stopDiscovery(discovery); }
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
      final c = Map<String,dynamic>.from(jsonDecode(raw) as Map);
      if (c['host'] is! String || InternetAddress.tryParse(c['host'] as String) == null || c['port'] != 8765 || c['hubId'] is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch('${c['pin']}') || !RegExp(r'^[a-f0-9]{64}$').hasMatch('${c['code']}')) throw const FormatException('Ungültiger Hub-QR-Code');
      final r = await request(c, '/api/v1/pair', body: {'code': c['code'], 'name': deviceName});
      c.remove('code'); c['token'] = r['token']; c['id'] = r['id'];
      await storage.write(key: 'hub', value: jsonEncode(c)); config = c; await check();
    });
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Family Sync Client')), body: SafeArea(top: false, child: ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Version 0.1.0'), Card(child: ListTile(title: Text(status), subtitle: Text(config == null ? 'Noch kein Hub' : 'Hub: ${config!['host']}'))),
    if (config == null) ...[TextField(controller: name, decoration: const InputDecoration(labelText: 'Gerätename')), FilledButton(onPressed: busy ? null : pair, child: const Text('QR-Code scannen'))],
    if (config != null) ...[FilledButton(onPressed: busy ? null : () => run(check), child: const Text('Verbindung prüfen')), Text('App-Freigaben: ${apps.isEmpty ? 'Keine' : apps}'), OutlinedButton(onPressed: busy ? null : () => run(() async { await storage.delete(key: 'hub'); config = null; status = 'Nicht gekoppelt'; }), child: const Text('Kopplung lokal entfernen'))],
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
