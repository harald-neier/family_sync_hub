import 'dart:async';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'demo_page.dart';
import 'demo_session.dart';

void main() => runApp(const HubApp());

class HubApp extends StatelessWidget {
  const HubApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Family Sync Hub',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: const Dashboard(),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  static const channel = MethodChannel('family_sync_hub/control');
  Map<String, dynamic> status = {};
  String error = '';
  bool busy = false;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => refresh());
  }
  @override
  void dispose() { timer.cancel(); super.dispose(); }
  Future<void> refresh() async {
    try {
      final value = await channel.invokeMapMethod<String, dynamic>('status');
      if (mounted) setState(() { status = value ?? {}; });
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
  }
  Future<void> openDemo() async {
    setState(() { busy = true; error = ''; });
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const DemoPage()),
      );
    } finally {
      try { await const DemoNative().stop(); }
      catch (e) { if (mounted) setState(() => error = e.toString()); }
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> command(String name) async {
    setState(() { busy = true; error = ''; });
    try { await channel.invokeMethod<void>(name); await refresh(); }
    catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> editVocRole(String id) async {
    try {
      final grants = await channel.invokeListMethod<dynamic>('scopeGrants', id) ?? [];
      String? modeFor(String scope) {
        for (final g in grants) {
          if (g['app']=='voc_wizard' && g['scope']==scope) return g['mode'] as String;
        }
        return null;
      }
      final catalog=modeFor('vw_catalog_v2'), progress=modeFor('vw_progress_v2');
      var role = catalog==progress ? (catalog=='write' ? 'learner' : catalog=='read' ? 'parent' : 'none') : 'none';
      if(!mounted)return;
      final saved = await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,update)=>AlertDialog(
        title:const Text('Voc Wizard – Geräterolle'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          for(final entry in {'learner':'Lern-App – Lernstoff teilen, eigenen Fortschritt senden','parent':'Parent – Lernstoff und Fortschritte lesen','none':'Keine Datenfreigabe'}.entries)
            ListTile(title:Text(entry.value),leading:Icon(role==entry.key?Icons.radio_button_checked:Icons.radio_button_unchecked),onTap:()=>update(()=>role=entry.key)),
        ])),
        actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Abbrechen')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Speichern'))],
      )));
      if(saved==true) await channel.invokeMethod<void>('vocRole',{'id':id,'role':role});
    } catch(e) { if(mounted)setState(()=>error=e.toString()); }
  }
  Future<void> editScopes(String id, String app) async {
    if(app=='voc_wizard') { await editVocRole(id); return; }

    final scope = TextEditingController(text: 'shared');
    String mode = 'none';
    try {
      final grants = await channel.invokeListMethod<dynamic>('scopeGrants', id) ?? [];
      String storedMode() {
        for (final g in grants) {
          if (g['app'] == app && g['scope'] == scope.text.trim()) {
            return g['mode'] as String;
          }
        }
        return 'none';
      }
      mode = storedMode();
      if (!mounted) return;
      final saved = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Datenbereich-Freigaben'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final g in grants.where((g) => g['app'] == app)) Text("${g['app']} / ${g['scope']}: ${g['mode']}"),
          TextField(controller: scope, onChanged: (_) => update(() => mode = storedMode()), decoration: const InputDecoration(labelText: 'Scope-ID')),
          for (final m in ['none','read','write']) TextButton(onPressed: () => update(() => mode = m), child: Text('${mode == m ? "✓ " : ""}$m')),
        ])), actions: [TextButton(onPressed: () => Navigator.pop(context,false), child: const Text('Abbrechen')), TextButton(onPressed: () => Navigator.pop(context,true), child: const Text('Speichern'))],
      )));
      if (saved == true) await channel.invokeMethod<void>('scopeGrant', {'id':id,'app':app,'scope':scope.text.trim(),'mode':mode});
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { scope.dispose(); }
  }
  List<dynamic> get devices => (status['devices'] as List?) ?? [];
  List<String> appGroups() => (devices.expand<String>((d) {
    final apps = '${d['apps']}'.split(',').where((a) => a.isNotEmpty).toList();
    return apps.isEmpty ? [''] : apps;
  }).toSet().toList()..sort());
  List<dynamic> devicesFor(String app) => devices.where((d) => app.isEmpty ? '${d['apps']}'.isEmpty : '${d['apps']}'.split(',').contains(app)).toList();
  String appLabel(String app) => switch (app) {
    'kuehlschrank' => 'Kühlschrank', 'kuechenzauber' => 'Küchenzauber',
    'voc_wizard' => 'Voc Wizard', '' => 'Alt-Kopplungen ohne Freigabe', _ => app,
  };
  Future<void> editLegacy(dynamic device) async {
    final selected = '${device['apps']}'.split(',').where((s) => s.isNotEmpty).toSet();
    final choices = {'voc_wizard', 'kuechenzauber', 'kuehlschrank', ...selected};
    final saved = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
      title: const Text('App-Freigaben (Alt-Kopplung)'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final app in choices) CheckboxListTile(title: Text(appLabel(app)), value: selected.contains(app), onChanged: (v) => update(() { if (v == true) { selected.add(app); } else { selected.remove(app); } })),
      ])), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Speichern'))],
    )));
    if (saved == true) {
      try { await channel.invokeMethod<void>('permissions', {'id': device['id'], 'apps': selected.join(',')}); await refresh(); }
      catch (e) { if (mounted) setState(() => error = e.toString()); }
    }
  }
  Future<void> removePairing(dynamic device, String app) async {
    final saved = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Kopplung entfernen?'),
      content: Text('${device['name']} – ${appLabel(app)}'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Entfernen'))],
    ));
    if (saved != true) return;
    try {
      final remaining = '${device['apps']}'.split(',').where((a) => a.isNotEmpty && a != app).toList();
      if (remaining.isEmpty) { await channel.invokeMethod<void>('revoke', device['id']); }
      else { await channel.invokeMethod<void>('permissions', {'id': device['id'], 'apps': remaining.join(',')}); }
      await refresh();
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
  }
  Widget field(String name, Object? value) => ListTile(dense: true, title: Text(name), trailing: FlexibleValue(value: '${value ?? "–"}'));
  @override
  Widget build(BuildContext context) {
    final running = status['running'] == true;
    final ip = status['ip'] as String? ?? '';
    final events = (status['events'] as List?) ?? [];
    final issue = status['error'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family Sync Hub'),
        actions: [
          IconButton(
            tooltip: 'Datenschutz',
            icon: const Icon(Icons.privacy_tip_outlined),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Datenschutz'),
                content: const SingleChildScrollView(
                  child: Text(
                    'Der Hub speichert Gerätezuordnungen, Freigaben und die '
                    'von gekoppelten Apps übertragenen Daten lokal auf diesem Gerät. '
                    'Dazu können je nach App Lernfortschritte, Namen und eigene '
                    'Inhalte gehören. Der Dienst überträgt Daten über HTTPS '
                    'an freigegebene Geräte im lokalen Netzwerk. Der Hub nutzt '
                    'keinen eigenen Cloud-Dienst und enthält keine Werbung. '
                    'Die Kopplung kann jederzeit widerrufen werden; vorhandene '
                    'Hub-Daten bleiben dabei gespeichert. Über Android '
                    'Einstellungen > Apps > Family Sync Hub > Speicher > '
                    'Daten löschen kannst du den Hub vollständig zurücksetzen. '
                    'Dabei gehen die Hub-Daten und Kopplungen verloren. '
                    'Der Demo-Modus verwendet getrennte Beispieldaten im Arbeitsspeicher; '
                    'diese werden beim Beenden verworfen. '
                    'Die Play-Version schließt App-Daten von der automatischen '
                    'Android-Sicherung und Geräteübertragung aus. '
                    'Kontakt: siehe Google-Play-Store-Eintrag.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Schließen'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(top: false, child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Version 0.3.8'),
        OutlinedButton.icon(
          onPressed: busy ? null : openDemo,
          icon: const Icon(Icons.science_outlined),
          label: const Text('Demo-Modus / Demo mode'),
        ),
        Card(child: Column(children: [
          ListTile(leading: Icon(running ? Icons.check_circle : Icons.stop_circle, color: running ? Colors.teal : Colors.grey), title: Text(running ? (ip.isEmpty ? 'Dienst aktiv – Server wartet' : 'Hub aktiv') : 'Hub gestoppt')),
          field('WLAN-IP', ip.isEmpty ? '–' : ip),
          field('Port', 8765), field('mDNS', status['discovery']),
          field('Laufzeit', '${status['uptime'] ?? 0} s'), field('HTTP-Anfragen', status['requests'] ?? 0),
          field('Akkuoptimierung', status['batteryExempt'] == true ? 'Ausgenommen' : 'Nicht ausgenommen'),
        ])),
        if (status['batteryExempt'] == false)
          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Akkuoptimierung aktiv', style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.error,
              )),
              const SizedBox(height: 8),
              const Text('Android kann den Hub im Hintergrund einschränken. '
                'Für den Dauerbetrieb empfehlen wir unter Akku die Einstellung '
                '„Nicht eingeschränkt“. Dadurch kann der Akkuverbrauch steigen.'),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: busy ? null : () => command('battery'),
                child: const Text('Akku-Einstellungen öffnen')),
            ]),
          )),
        if (issue.isNotEmpty) Text(issue),
        if (error.isNotEmpty) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: busy ? null : () => command(running ? 'stop' : 'start'), icon: Icon(running ? Icons.stop : Icons.play_arrow), label: Text(running ? 'Hub stoppen' : 'Hub starten')),
        if (status['batteryExempt'] != false)
          OutlinedButton(onPressed: busy ? null : () => command('battery'), child: const Text('Akku-Einstellungen öffnen')),
        if (ip.isNotEmpty) SelectableText('https://$ip:8765/api/v1/health'),
        OutlinedButton(onPressed: running && ip.isNotEmpty ? () async {
          try {
            final payload = await channel.invokeMethod<String>('pairing');
            if (!context.mounted || payload == null) return;
            await showDialog<void>(context: context, builder: (context) => AlertDialog(
              title: const Text('Gerät koppeln'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                QrImageView(data: payload, size: 220),
                const Text('Einmalig gültig, 5 Minuten.'),
                SelectableText(payload),
              ]),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Schließen'))],
            ));
          } catch (e) { if (mounted) setState(() => error = e.toString()); }
        } : null, child: const Text('Gerät koppeln')),
        field('Hub-ID', status['hubId']),
        Text('Gekoppelte Apps', style: Theme.of(context).textTheme.titleLarge),
        for (final app in appGroups()) Card(child: ExpansionTile(
          key: PageStorageKey(app),
          title: Text(appLabel(app)),
          subtitle: Text('${devicesFor(app).length} Kopplungen'),
          children: [for (final device in devicesFor(app)) ListTile(
            title: Text('${device['name']}'),
            subtitle: Text(app.isEmpty ? 'Alt-Kopplung ohne App-Freigabe' : 'App: $app'),
            leading: app.isEmpty ? null : IconButton(icon: const Icon(Icons.lock_outline), onPressed: () => editScopes(device['id'] as String, app)),
            trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => removePairing(device, app)),
            onTap: '${device['boundApp'] ?? ''}'.isEmpty ? () => editLegacy(device) : null,
          )],
        )),
        const SizedBox(height: 16),
        Text('Ereignisprotokoll', style: Theme.of(context).textTheme.titleLarge),
        if (events.isEmpty) const Text('Noch keine Ereignisse'),
        for (final event in events) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('$event')),
      ])),
    );
  }
}
class FlexibleValue extends StatelessWidget {
  final String value;
  const FlexibleValue({super.key, required this.value});
  @override
  Widget build(BuildContext context) => ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(value, textAlign: TextAlign.end));
}
