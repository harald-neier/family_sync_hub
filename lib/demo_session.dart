import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

const _demoApp = 'kuechenzauber';
const _scope = 'shared';
const _recordId = 'sample-pasta';
const _data = '/api/v1/data/$_demoApp/$_scope';
const _sync = '/api/v1/sync/$_demoApp/$_scope';

/// A demo endpoint can only be used on this phone, with its own certificate.
class DemoPairing {
  DemoPairing.parse(String raw) {
    final json = jsonDecode(raw);
    if (json is! Map ||
        json['host'] != '127.0.0.1' ||
        json['port'] is! int ||
        (json['port'] as int) < 1 ||
        (json['port'] as int) > 65535 ||
        json['port'] == 8765 ||
        json['hubId'] is! String ||
        (json['hubId'] as String).isEmpty ||
        !_hex(json['pin']) ||
        !_hex(json['code'])) {
      throw const FormatException('Invalid local demo pairing');
    }
    port = json['port'] as int;
    pin = json['pin'] as String;
    code = json['code'] as String;
    hubId = json['hubId'] as String;
  }

  static bool _hex(Object? value) =>
      value is String && value.length == 64 && RegExp(r'^[a-f0-9]{64}$').hasMatch(value);

  late final int port;
  late final String pin;
  late final String code;
  late final String hubId;

  bool sameServer(DemoPairing other) =>
      port == other.port && pin == other.pin && hubId == other.hubId;
}

class DemoHttpError implements Exception {
  const DemoHttpError(this.status);
  final int status;
  @override
  String toString() => 'HTTPS $status';
}

/// The same wire protocol as FamilySyncClient, but strictly local and
/// ephemeral: no scanner, discovery, proxy, secure storage or saved tokens.
class DemoTransport {
  const DemoTransport();

  Future<Map<String, dynamic>> request(
    DemoPairing endpoint,
    String path, {
    String? token,
    Map<String, dynamic>? body,
  }) async {
    final client = HttpClient(
      context: SecurityContext(withTrustedRoots: false),
    );
    client.connectionTimeout = const Duration(seconds: 5);
    client.findProxy = (_) => 'DIRECT';
    client.badCertificateCallback = (cert, host, port) =>
        host == '127.0.0.1' &&
        port == endpoint.port &&
        sha256.convert(cert.der).toString() == endpoint.pin;
    try {
      final uri = Uri(
        scheme: 'https',
        host: '127.0.0.1',
        port: endpoint.port,
        path: path,
      );
      final req = await client
          .openUrl(body == null ? 'GET' : 'POST', uri)
          .timeout(const Duration(seconds: 6));
      req.followRedirects = false;
      if (token != null) req.headers.set('Authorization', 'Bearer $token');
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final response = await req.close().timeout(const Duration(seconds: 6));
      final raw = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != (body == null ? 200 : 201)) {
        throw DemoHttpError(response.statusCode);
      }
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } finally {
      client.close(force: true);
    }
  }
}

class _Peer {
  const _Peer(this.id, this.token);
  final String id;
  final String token;
}

/// Demo-only method channel; cannot change production settings.
class DemoNative {
  const DemoNative();
  static const _channel = MethodChannel('family_sync_hub/demo');

  Future<String> start() async =>
      (await _channel.invokeMethod<String>('start'))!;
  Future<String> pairing() async =>
      (await _channel.invokeMethod<String>('pairing'))!;
  Future<void> readOnly(String id) =>
      _channel.invokeMethod<void>('readOnly', id);
  Future<void> stop() => _channel.invokeMethod<void>('stop');
}

class DemoSession {
  DemoSession({
    this.native = const DemoNative(),
    this.transport = const DemoTransport(),
  });

  final DemoNative native;
  final DemoTransport transport;
  DemoPairing? _endpoint;
  _Peer? _writer;
  _Peer? _reader;
  int _changeId = 0;
  bool ready = false;
  int writerRevision = 0;
  int writerPortions = 0;
  int readerRevision = 0;
  int readerPortions = 0;
  int cursor = 0;
  bool? writeDenied;
  int? pendingPortions;
  final events = <String>[];

  int? get port => _endpoint?.port;

  void _log(String event) {
    events.insert(0, event);
    if (events.length > 30) events.removeLast();
  }

  Future<_Peer> _pair(DemoPairing pairing, String name) async {
    final response = await transport.request(
      pairing,
      '/api/v1/pair',
      body: {'code': pairing.code, 'name': name, 'appId': _demoApp},
    );
    final id = response['id'];
    final token = response['token'];
    if (id is! String || id.isEmpty || !DemoPairing._hex(token)) {
      throw const FormatException('Invalid demo credentials');
    }
    final peer = _Peer(id, token as String);
    final device = await _request(peer, '/api/v1/device');
    if (device['hubId'] != pairing.hubId ||
        device['id'] != id ||
        device['apps'] != _demoApp) {
      throw StateError('Wrong demo peer identity');
    }
    await _request(peer, '/api/v1/access/$_demoApp');
    _log('$name: POST /pair → 201 · GET /device → 200');
    return peer;
  }

  Future<Map<String, dynamic>> _request(
    _Peer peer,
    String path, {
    Map<String, dynamic>? body,
  }) => transport.request(_endpoint!, path, token: peer.token, body: body);

  Future<void> start() async {
    await stop();
    try {
      final first = DemoPairing.parse(await native.start());
      _endpoint = first;
      final health = await transport.request(first, '/api/v1/health');
      if (health['status'] != 'ok' || health['name'] != 'Family Sync Hub') {
        throw StateError('Unexpected demo server response');
      }
      _log('GET /health → 200 · HTTPS');
      _writer = await _pair(first, 'Demo A');
      final next = DemoPairing.parse(await native.pairing());
      if (!first.sameServer(next) || first.code == next.code) {
        throw StateError('Invalid second demo invitation');
      }
      _reader = await _pair(next, 'Demo B');
      await native.readOnly(_reader!.id);
      _log('B: read-only scope grant');
      await _write(2, 0);
      await _pull();
      ready = true;
    } catch (_) {
      try {
        await stop();
      } catch (_) {
        // Preserve the original error; dashboard also requests cleanup.
      }
      rethrow;
    }
  }

  Map<String, dynamic> _change(int portions, int base) => {
    'changeId': 'demo-${++_changeId}',
    'collection': 'recipes',
    'recordId': _recordId,
    'baseRevision': base,
    'payload': {'title': 'Tomato pasta', 'portions': portions},
    'deleted': false,
  };

  Future<Map<String, dynamic>> _push(_Peer peer, int portions, int base) async {
    final result = await _request(
      peer,
      '$_sync/push',
      body: {'changes': [_change(portions, base)]},
    );
    final rows = result['results'] as List;
    if (rows.length != 1) throw StateError('Unexpected push result');
    return Map<String, dynamic>.from(rows.single as Map);
  }

  Future<void> _write(int portions, int base) async {
    final result = await _push(_writer!, portions, base);
    if (result['status'] != 'applied') {
      throw StateError('Expected applied demo change');
    }
    writerRevision = result['revision'] as int;
    writerPortions = portions;
    _log('A: POST /push → 201 · applied · rev $writerRevision');
  }

  Future<void> write() async {
    _checkReady();
    if (pendingPortions != null) throw StateError('Resolve conflict first');
    await _write(writerPortions + 1, writerRevision);
  }

  Future<void> _pull() async {
    bool more;
    do {
      final result = await _request(
        _reader!,
        '$_sync/pull',
        body: {'cursor': cursor},
      );
      for (final item in result['changes'] as List) {
        if (item['recordId'] == _recordId && item['collection'] == 'recipes') {
          readerRevision = item['revision'] as int;
          readerPortions = item['payload']['portions'] as int;
        }
      }
      final next = result['nextCursor'] as int;
      more = result['hasMore'] == true;
      if (next < cursor || (more && next == cursor)) {
        throw StateError('Invalid demo pull cursor');
      }
      cursor = next;
      _log('B: POST /pull → 201 · cursor $cursor');
    } while (more);
  }

  Future<void> pull() async {
    _checkReady();
    await _pull();
  }

  Future<void> testReadOnly() async {
    _checkReady();
    writeDenied = null;
    try {
      await _push(_reader!, writerPortions + 1, writerRevision);
    } on DemoHttpError catch (error) {
      if (error.status != 403) rethrow;
      writeDenied = true;
      _log('B: POST /push → 403 Forbidden');
      // A rejected write must not revoke read access.
      await _pull();
      return;
    }
    writeDenied = false;
    throw StateError('Read-only client unexpectedly allowed to write');
  }

  Future<void> conflict() async {
    _checkReady();
    if (pendingPortions != null) throw StateError('Resolve conflict first');
    final proposed = writerPortions + 2;
    final result = await _push(_writer!, proposed, writerRevision - 1);
    if (result['status'] != 'conflict') {
      throw StateError('Expected stale revision conflict');
    }
    pendingPortions = proposed;
    _log('A: POST /push → 201 · conflict');
  }

  Future<void> resolve({required bool keepChange}) async {
    _checkReady();
    final pending = pendingPortions;
    if (pending == null) return;
    final result = await _request(_writer!, _data);
    final record = (result['records'] as List).singleWhere(
      (row) => row['recordId'] == _recordId && row['collection'] == 'recipes',
    );
    writerRevision = record['revision'] as int;
    writerPortions = record['payload']['portions'] as int;
    _log('A: GET /data → 200 · rev $writerRevision');
    if (keepChange) await _write(pending, writerRevision);
    pendingPortions = null;
    await _pull();
  }

  void _checkReady() {
    if (!ready) throw StateError('Demo not running');
  }

  Future<void> stop() async {
    ready = false;
    _writer = null;
    _reader = null;
    _endpoint = null;
    _changeId = 0;
    writerRevision = 0;
    writerPortions = 0;
    readerRevision = 0;
    readerPortions = 0;
    cursor = 0;
    writeDenied = null;
    pendingPortions = null;
    events.clear();
    await native.stop();
  }
}
