import 'dart:convert';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:teltonika_mcp/src/rutos/rest_client.dart';
import 'package:teltonika_mcp/teltonika_mcp.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

Map<String, dynamic> _json(CallToolResult result) =>
    jsonDecode(_text(result)) as Map<String, dynamic>;

RutosRestClient _client({
  Map<String, dynamic> device = const {},
  Map<String, dynamic> firmware = const {},
  Map<String, dynamic> ping = const {},
}) {
  final fake = FakeHttpClient.handler((request) {
    final path = request.url.path;
    if (path == '/api/login') {
      return FakeResponse.json(200, data: {
        'data': {'token': 't', 'expires': 299},
      });
    }
    if (path == '/api/v1/system/device/status') {
      return FakeResponse.json(200, data: {
        'data': [device],
      });
    }
    if (path == '/api/v1/system/fota/device/status') {
      return FakeResponse.json(200, data: {
        'data': [firmware],
      });
    }
    if (path == '/api/v1/diagnostics/ping' && request.method == 'POST') {
      return FakeResponse.json(200, data: {
        'data': [ping],
      });
    }
    return FakeResponse(404, body: 'unexpected ${request.method} $path');
  });
  final cfg = ServerConfig(host: 'r.local', username: 'u', password: 'p');
  return RutosRestClient(
    config: cfg,
    httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
  );
}

Future<CallToolResult> _dispatch(
  RutosRestClient client,
  Map<String, dynamic> args,
) =>
    buildTeltonikaRouter(client: client).dispatch(args);

void main() {
  test('device-status maps identity and uptime', () async {
    final client = _client(device: {
      'model': 'TCR100',
      'firmware': 'TCR1_R_00.07.06.3',
      'serial': 'SN1',
      'uptime': 100,
    });
    final json = _json(await _dispatch(client, {'operation': 'device-status'}));
    expect(json['model'], 'TCR100');
    expect(json['firmware'], 'TCR1_R_00.07.06.3');
    expect(json['serial'], 'SN1');
    expect(json['uptime_seconds'], 100);
  });

  test('device-status merges grouped payloads and nested resource fields',
      () async {
    // Live TCR100 regression: the payload groups fields into sub-objects and
    // nests memory/load, which previously parsed as all-null.
    final client = _client(device: {
      'static': {
        'model': 'TCR100',
        'serial': 'SN1',
        'firmware_version': 'TCR1_R_00.07.14.2',
      },
      'dynamic': {
        'uptime': 4200,
        'memory': {'total': 256, 'free': 64},
        'load': [0.42, 0.30, 0.25],
      },
    });
    final json = _json(await _dispatch(client, {'operation': 'device-status'}));
    expect(json['model'], 'TCR100');
    expect(json['firmware'], 'TCR1_R_00.07.14.2');
    expect(json['serial'], 'SN1');
    expect(json['uptime_seconds'], 4200);
    expect(json['memory_usage'], 75);
    expect(json['cpu_usage'], 0.42);
  });

  test('firmware-status reports an available update', () async {
    final client = _client(firmware: {
      'version': '1.0',
      'available': '1.1',
      'update_available': true,
    });
    final json =
        _json(await _dispatch(client, {'operation': 'firmware-status'}));
    expect(json['installed'], '1.0');
    expect(json['available'], '1.1');
    expect(json['update_available'], isTrue);
  });

  test('firmware-status infers no update from equal versions', () async {
    final client = _client(firmware: {'version': '1.1', 'available': '1.1'});
    final json =
        _json(await _dispatch(client, {'operation': 'firmware-status'}));
    expect(json['update_available'], isFalse);
  });

  test('ping defaults the host and reports reachability', () async {
    final client =
        _client(ping: {'reachable': true, 'rtt': 12.5, 'packet_loss': 0});
    final json = _json(await _dispatch(client, {'operation': 'ping'}));
    expect(json['host'], '8.8.8.8');
    expect(json['reachable'], isTrue);
    expect(json['rtt_ms'], 12.5);
    expect(json['packet_loss'], 0);
  });

  test('ping accepts a custom host', () async {
    final client = _client(ping: {'reachable': true, 'packet_loss': 0});
    final json =
        _json(await _dispatch(client, {'operation': 'ping', 'host': '1.1.1.1'}));
    expect(json['host'], '1.1.1.1');
  });

  test('ping reports an unreachable host', () async {
    final client =
        _client(ping: {'reachable': false, 'packet_loss': 100});
    final json = _json(await _dispatch(client, {'operation': 'ping'}));
    expect(json['reachable'], isFalse);
    expect(json['packet_loss'], 100);
  });
}
