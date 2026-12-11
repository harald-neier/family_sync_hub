import 'dart:async';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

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
  Future<void> command(String name) async {
    setState(() { busy = true; error = ''; });
    try { await channel.invokeMethod<void>(name); await refresh(); }
    catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Widget field(String name, Object? value) => ListTile(dense: true, title: Text(name), trailing: FlexibleValue(value: '${value ?? "–"}'));
  @override
  Widget build(BuildContext context) {
    final running = status['running'] == true;
    final ip = status['ip'] as String? ?? '';
    final events = (status['events'] as List?) ?? [];
    final issue = status['error'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Family Sync Hub')),
      body: SafeArea(top: false, child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Version 0.2.1'),
        Card(child: Column(children: [
          ListTile(leading: Icon(running ? Icons.check_circle : Icons.stop_circle, color: running ? Colors.teal : Colors.grey), title: Text(running ? (ip.isEmpty ? 'Dienst aktiv – Server wartet' : 'Hub aktiv') : 'Hub gestoppt')),
          field('WLAN-IP', ip.isEmpty ? '–' : ip),
          field('Port', 8765), field('mDNS', status['discovery']),
          field('Laufzeit', '${status['uptime'] ?? 0} s'), field('HTTP-Anfragen', status['requests'] ?? 0),
          field('Akkuoptimierung', status['batteryExempt'] == true ? 'Ausgenommen' : 'Nicht ausgenommen'),
        ])),
        if (issue.isNotEmpty) Text(issue),
        if (error.isNotEmpty) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: busy ? null : () => command(running ? 'stop' : 'start'), icon: Icon(running ? Icons.stop : Icons.play_arrow), label: Text(running ? 'Hub stoppen' : 'Hub starten')),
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
        const Text('Gekoppelte Geräte'),
        for (final device in (status['devices'] as List? ?? [])) ListTile(
          title: Text('${device['name']}'), subtitle: Text('${device['apps']}'),
          trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
            await channel.invokeMethod<void>('revoke', device['id']); await refresh();
          }),
          onTap: () async {
            final selected = <String>{...('${device['apps']}').split(',').where((s) => s.isNotEmpty)};
            final saved = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
              title: const Text('App-Freigaben'), content: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final app in ['voc_wizard', 'kuechenzauber', 'kuehlschrank']) CheckboxListTile(title: Text(app), value: selected.contains(app), onChanged: (v) => update(() { if (v == true) { selected.add(app); } else { selected.remove(app); } })),
              ]), actions: [TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Speichern'))],
            )));
            if (saved == true) { await channel.invokeMethod<void>('permissions', {'id': device['id'], 'apps': selected.join(',')}); await refresh(); }
          },
        ),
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
