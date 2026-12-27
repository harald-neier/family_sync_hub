import 'dart:convert';

import 'package:family_sync_hub/demo_session.dart';
import 'package:flutter_test/flutter_test.dart';

final _pin = List.filled(64, 'a').join();
String _invitation({
  String host = '127.0.0.1',
  int port = 43210,
  String? pin,
  String? code,
  String hubId = 'demo-hub',
}) => jsonEncode({
  'host': host,
  'port': port,
  'pin': pin ?? _pin,
  'code': code ?? List.filled(64, 'b').join(),
  'hubId': hubId,
});

// In-memory test double for the wire contract. Actual TLS, SQLite and
// AndroidKeyStore are exercised by the on-device regression checklist.
class _Native extends DemoNative {
  bool running = false;
  String? readOnlyId;
  int paired = 0;
  int revision = 0;
  int portions = 0;
  final changes = <Map<String, dynamic>>[];
  final tokens = <String, String>{};

  @override
  Future<String> start() async {
    running = true;
    return _invitation();
  }

  @override
  Future<String> pairing() async =>
      _invitation(code: List.filled(64, 'c').join());

  @override
  Future<void> readOnly(String id) async { readOnlyId = id; }

  @override
  Future<void> stop() async {
    running = false;
    readOnlyId = null;
    paired = 0;
    revision = 0;
    portions = 0;
    changes.clear();
    tokens.clear();
  }
}

class _Transport extends DemoTransport {
  const _Transport(this.native);
  final _Native native;

  @override
  Future<Map<String, dynamic>> request(
    DemoPairing endpoint,
    String path, {
    String? token,
    Map<String, dynamic>? body,
  }) async {
    if (!native.running) throw StateError('Stopped test server');
    if (path == '/api/v1/health') {
      return {'status': 'ok', 'name': 'Family Sync Hub'};
    }
    if (path == '/api/v1/pair') {
      expect(body!['appId'], 'kuechenzauber');
      final id = 'peer-${++native.paired}';
      final token = List.filled(64, native.paired.toString()).join();
      native.tokens[token] = id;
      return {'id': id, 'token': token};
    }
    final id = native.tokens[token];
    if (id == null) throw const DemoHttpError(403);
    if (path == '/api/v1/device') {
      return {'id': id, 'hubId': endpoint.hubId, 'apps': 'kuechenzauber'};
    }
    if (path == '/api/v1/access/kuechenzauber') return {'status': 'ok'};
    if (path.endsWith('/push')) {
      if (id == native.readOnlyId) throw const DemoHttpError(403);
      final item = (body!['changes'] as List).single as Map;
      if (item['baseRevision'] != native.revision) {
        return {'results': [{'status': 'conflict'}]};
      }
      native.revision++;
      native.portions = item['payload']['portions'] as int;
      native.changes.add({
        'collection': 'recipes',
        'recordId': 'sample-pasta',
        'revision': native.revision,
        'payload': {'portions': native.portions},
      });
      return {'results': [{'status': 'applied', 'revision': native.revision}]};
    }
    if (path.endsWith('/pull')) {
      final cursor = body!['cursor'] as int;
      return {
        'changes': native.changes.skip(cursor).toList(),
        'nextCursor': native.changes.length,
        'hasMore': false,
      };
    }
    if (path == '/api/v1/data/kuechenzauber/shared') {
      return {'records': [native.changes.last]};
    }
    throw StateError('Unexpected path: $path');
  }
}

class _WrongSecondPairing extends _Native {
  @override
  Future<String> pairing() async => _invitation(hubId: 'wrong');
}

void main() {
  test('Demo pairing rejects LAN, production port and malformed pins', () {
    final valid = DemoPairing.parse(_invitation());
    expect(valid.port, 43210);
    for (final raw in [
      _invitation(host: '192.168.1.1'),
      _invitation(host: 'localhost'),
      _invitation(port: 8765),
      _invitation(port: 0),
      _invitation(port: 65536),
      _invitation(pin: 'bad'),
      _invitation(code: 'bad'),
    ]) {
      expect(() => DemoPairing.parse(raw), throwsFormatException);
    }
    expect(valid.sameServer(DemoPairing.parse(_invitation(hubId: 'other'))), isFalse);
  });

  test('Startup failure discards partial demo session', () async {
    final native = _WrongSecondPairing();
    final session = DemoSession(native: native, transport: _Transport(native));
    await expectLater(session.start(), throwsStateError);
    expect(session.ready, isFalse);
    expect(session.port, isNull);
    expect(native.running, isFalse);
    expect(native.tokens, isEmpty);
  });

  test('Demo push, incremental pull, real response-driven denial and conflicts', () async {
    final native = _Native();
    final session = DemoSession(native: native, transport: _Transport(native));
    await session.start();
    expect(session.ready, isTrue);
    expect(native.tokens.length, 2);
    expect(session.writerPortions, 2);
    expect(session.readerPortions, 2);
    expect(session.cursor, 1);

    await session.write();
    expect(session.writerPortions, 3);
    expect(session.readerPortions, 2);
    await session.pull();
    expect(session.readerPortions, 3);
    expect(session.cursor, 2);

    await session.testReadOnly();
    expect(session.writeDenied, isTrue);
    expect(native.revision, 2);
    await session.conflict();
    expect(session.pendingPortions, 5);
    expect(native.revision, 2);
    await session.resolve(keepChange: true);
    expect(session.writerPortions, 5);
    expect(session.readerPortions, 5);
    expect(session.cursor, 3);
    expect(session.pendingPortions, isNull);

    await session.conflict();
    await session.resolve(keepChange: false);
    expect(session.writerRevision, 3);
    expect(session.readerPortions, 5);

    await session.start();
    expect(session.readerPortions, 2);
    expect(session.cursor, 1);
    expect(session.writeDenied, isNull);
    await session.stop();
    expect(session.ready, isFalse);
    expect(session.port, isNull);
    expect(native.running, isFalse);
    expect(native.tokens, isEmpty);
  });
}
