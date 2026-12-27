import 'package:material_ui/material_ui.dart';

import 'demo_session.dart';

class DemoPage extends StatefulWidget {
  const DemoPage({super.key, this.session});
  final DemoSession? session;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  late final DemoSession _session = widget.session ?? DemoSession();
  late bool _english =
      WidgetsBinding.instance.platformDispatcher.locale.languageCode != 'de';
  bool _busy = false;
  String? _error;

  String t(String german, String english) => _english ? english : german;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exit() async {
    if (_busy) return;
    await _run(_session.stop);
    if (mounted && _error == null) Navigator.of(context).pop();
  }

  Widget _peer(String name, String role, int portions, int revision) => Card(
    child: ListTile(
      leading: Icon(name == 'Demo A' ? Icons.edit_outlined : Icons.visibility),
      title: Text('$name · $role'),
      subtitle: Text(
        '${t('Tomatenpasta', 'Tomato pasta')} · '
        '$portions ${t('Portionen', 'servings')}\n'
        '${t('Revision', 'Revision')} $revision',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ready = _session.ready;
    final pending = _session.pendingPortions;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t('Demo-Modus', 'Demo mode')),
          actions: [
            TextButton(
              onPressed: () => setState(() => _english = !_english),
              child: Text(_english ? 'DE' : 'EN'),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t('Nur Beispieldaten', 'Sample data only'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(t(
                        'Zwei integrierte Test-Clients koppeln sich per HTTPS '
                        'mit einem separaten Hub auf diesem Handy. Kein WLAN, '
                        'kein zweites Gerät, kein Konto notwendig. Deine echten '
                        'Daten, Kopplungen und der WLAN-Hub bleiben unverändert. '
                        'Beim Beenden werden die Beispieldaten verworfen.',
                        'Two built-in test clients pair over HTTPS with a '
                        'separate hub on this phone. No Wi-Fi, second device '
                        'or account needed. Your real records, pairings and '
                        'Wi-Fi hub remain unchanged. Sample data is discarded '
                        'when you exit.',
                      )),
                    ],
                  ),
                ),
              ),
              if (_busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text(t('HTTPS-Anfragen laufen …', 'HTTPS requests in progress …')),
              ],
              if (_error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '${t('Fehler', 'Error')}: $_error',
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                ),
              if (!ready)
                FilledButton.icon(
                  onPressed: _busy ? null : () => _run(_session.start),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(t('Demo starten', 'Start demo')),
                )
              else ...[
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(t('Zwei Clients gekoppelt', 'Two clients paired')),
                  subtitle: Text('HTTPS · 127.0.0.1:${_session.port}'),
                ),
                _peer(
                  'Demo A',
                  t('Lesen & Schreiben', 'Read & write'),
                  _session.writerPortions,
                  _session.writerRevision,
                ),
                _peer(
                  'Demo B',
                  t('Nur Lesen', 'Read only'),
                  _session.readerPortions,
                  _session.readerRevision,
                ),
                Text('${t('Cursor von B', 'Cursor for B')}: ${_session.cursor}'),
                const SizedBox(height: 12),
                Text(
                  t('Datensynchronisation', 'Data synchronization'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(t(
                  'Erhöhe die Portionenzahl bei A und hole die Änderung '
                  'anschließend mit B ab.',
                  'Increase the servings on A, then fetch the change on B.',
                )),
                FilledButton.icon(
                  onPressed: _busy || pending != null
                      ? null : () => _run(_session.write),
                  icon: const Icon(Icons.upload),
                  label: Text(t('A: +1 Portion senden (Push)', 'A: Send +1 serving (Push)')),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _run(_session.pull),
                  icon: const Icon(Icons.download),
                  label: Text(t('B: Änderung abrufen (Pull)', 'B: Fetch changes (Pull)')),
                ),
                const SizedBox(height: 12),
                Text(
                  t('Berechtigungen', 'Permissions'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _run(_session.testReadOnly),
                  child: Text(t('B: Schreiben versuchen', 'B: Try writing')),
                ),
                if (_session.writeDenied == true)
                  ListTile(
                    leading: const Icon(Icons.verified_user_outlined),
                    title: Text(t('Schreiben korrekt verweigert (403)', 'Write correctly denied (403)')),
                    subtitle: Text(t('Lesen bleibt möglich.', 'Read access remains available.')),
                  ),
                const SizedBox(height: 12),
                Text(
                  t('Konfliktbehandlung', 'Conflict handling'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                OutlinedButton(
                  onPressed: _busy || pending != null
                      ? null : () => _run(_session.conflict),
                  child: Text(t('Veraltete Revision senden', 'Send stale revision')),
                ),
                if (pending != null) Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('Versionskonflikt erkannt', 'Revision conflict detected'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(t(
                          'Server: ${_session.writerPortions} Portionen (rev ${_session.writerRevision})\n'
                          'Veraltete Änderung: $pending Portionen',
                          'Server: ${_session.writerPortions} servings (rev ${_session.writerRevision})\n'
                          'Stale change: $pending servings',
                        )),
                        FilledButton(
                          onPressed: _busy ? null : () => _run(
                            () => _session.resolve(keepChange: true),
                          ),
                          child: Text(t('Meine Änderung übernehmen', 'Keep my change')),
                        ),
                        TextButton(
                          onPressed: _busy ? null : () => _run(
                            () => _session.resolve(keepChange: false),
                          ),
                          child: Text(t('Serverstand behalten', 'Keep server version')),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  t('Echte HTTPS-Ergebnisse', 'Actual HTTPS results'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final event in _session.events)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(event),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _run(_session.start),
                  icon: const Icon(Icons.restart_alt),
                  label: Text(t('Beispieldaten zurücksetzen', 'Reset sample data')),
                ),
              ],
              TextButton.icon(
                onPressed: _busy ? null : _exit,
                icon: const Icon(Icons.exit_to_app),
                label: Text(t('Demo beenden', 'Exit demo')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
