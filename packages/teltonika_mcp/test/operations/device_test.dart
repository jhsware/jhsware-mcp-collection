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
  Map<String, dynamic> usage = const {},
  Map<String, dynamic> firmware = const {},
  Map<String, dynamic> ping = const {},
  Map<String, dynamic> traceroute = const {},
  Map<String, dynamic> nslookup = const {},
}) {
  final fake = FakeHttpClient.handler((request) {
    final path = request.url.path;
    if (path == '/api/login') {
      return FakeResponse.json(
        200,
        data: {
          'data': {'token': 't', 'expires': 299},
        },
      );
    }
    if (path == '/api/v1/system/device/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [device],
        },
      );
    }
    if (path == '/api/v1/system/device/usage/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [usage],
        },
      );
    }
    if (path == '/api/v1/firmware/device/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [firmware],
        },
      );
    }
    if (path == '/api/v1/firmware/device/updates/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [firmware],
        },
      );
    }
    if (path == '/api/v1/diagnostics/actions/ping' &&
        request.method == 'POST') {
      return FakeResponse.json(
        200,
        data: {
          'data': [ping],
        },
      );
    }
    if (path == '/api/v1/diagnostics/actions/traceroute' &&
        request.method == 'POST') {
      return FakeResponse.json(
        200,
        data: {
          'data': [traceroute],
        },
      );
    }
    if (path == '/api/v1/diagnostics/actions/nslookup' &&
        request.method == 'POST') {
      return FakeResponse.json(
        200,
        data: {
          'data': [nslookup],
        },
      );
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
) => buildTeltonikaRouter(client: client).dispatch(args);

void main() {
  test('device-status maps identity and uptime', () async {
    final client = _client(
      device: {
        'model': 'TCR100',
        'firmware': 'TCR1_R_00.07.06.3',
        'serial': 'SN1',
        'uptime': 100,
      },
    );
    final json = _json(await _dispatch(client, {'operation': 'device-status'}));
    expect(json['model'], 'TCR100');
    expect(json['firmware'], 'TCR1_R_00.07.06.3');
    expect(json['serial'], 'SN1');
    expect(json['uptime_seconds'], 100);
  });

  test(
    'device-status merges grouped payloads and nested resource fields',
    () async {
      // Live TCR100 regression: the payload groups fields into sub-objects and
      // nests memory/load, which previously parsed as all-null.
      final client = _client(
        device: {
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
        },
      );
      final json = _json(
        await _dispatch(client, {'operation': 'device-status'}),
      );
      expect(json['model'], 'TCR100');
      expect(json['firmware'], 'TCR1_R_00.07.14.2');
      expect(json['serial'], 'SN1');
      expect(json['uptime_seconds'], 4200);
      expect(json['memory_usage'], 75);
      expect(json['cpu_usage'], 0.42);
    },
  );

  test(
    'device-status merges identity and the separate usage endpoint',
    () async {
      // TCR100: identity is on /system/device/status; memory/cpu/uptime are on
      // the separate /system/device/usage/status endpoint.
      final client = _client(
        device: {'model': 'TCR100', 'serial': 'SN1', 'firmware': 'FW1'},
        usage: {'uptime': 8600, 'mem_usage': 55, 'cpu_usage': 12},
      );
      final json = _json(
        await _dispatch(client, {'operation': 'device-status'}),
      );
      expect(json['model'], 'TCR100');
      expect(json['firmware'], 'FW1');
      expect(json['uptime_seconds'], 8600);
      expect(json['memory_usage'], 55);
      expect(json['cpu_usage'], 12);
    },
  );
  test('firmware-status reports an available update', () async {
    final client = _client(
      firmware: {
        'version': '1.0',
        'available': '1.1',
        'update_available': true,
      },
    );
    final json = _json(
      await _dispatch(client, {'operation': 'firmware-status'}),
    );
    expect(json['installed'], '1.0');
    expect(json['available'], '1.1');
    expect(json['update_available'], isTrue);
  });

  test('firmware-status infers no update from equal versions', () async {
    final client = _client(firmware: {'version': '1.1', 'available': '1.1'});
    final json = _json(
      await _dispatch(client, {'operation': 'firmware-status'}),
    );
    expect(json['update_available'], isFalse);
  });

  test('ping defaults the host and reports reachability', () async {
    final client = _client(
      ping: {'reachable': true, 'rtt': 12.5, 'packet_loss': 0},
    );
    final json = _json(await _dispatch(client, {'operation': 'ping'}));
    expect(json['host'], '8.8.8.8');
    expect(json['reachable'], isTrue);
    expect(json['rtt_ms'], 12.5);
    expect(json['packet_loss'], 0);
  });

  test('ping accepts a custom host', () async {
    final client = _client(ping: {'reachable': true, 'packet_loss': 0});
    final json = _json(
      await _dispatch(client, {'operation': 'ping', 'host': '1.1.1.1'}),
    );
    expect(json['host'], '1.1.1.1');
  });

  test('ping reports an unreachable host', () async {
    final client = _client(ping: {'reachable': false, 'packet_loss': 100});
    final json = _json(await _dispatch(client, {'operation': 'ping'}));
    expect(json['reachable'], isFalse);
    expect(json['packet_loss'], 100);
  });

  test('traceroute requires a host', () async {
    final result = await _dispatch(_client(), {'operation': 'traceroute'});
    expect(_text(result), contains('required'));
  });

  test('traceroute returns the hop list', () async {
    final client = _client(
      traceroute: {
        'hops': [
          {'hop': 1, 'host': '10.0.0.1'},
          {'hop': 2, 'host': '8.8.8.8'},
        ],
      },
    );
    final json = _json(
      await _dispatch(client, {'operation': 'traceroute', 'host': '8.8.8.8'}),
    );
    expect(json['host'], '8.8.8.8');
    expect(json['hops'], hasLength(2));
  });

  test('nslookup requires a host', () async {
    final result = await _dispatch(_client(), {'operation': 'nslookup'});
    expect(_text(result), contains('required'));
  });

  test('nslookup returns resolved addresses', () async {
    final client = _client(
      nslookup: {
        'server': '1.1.1.1',
        'addresses': ['93.184.216.34'],
      },
    );
    final json = _json(
      await _dispatch(client, {'operation': 'nslookup', 'host': 'example.com'}),
    );
    expect(json['host'], 'example.com');
    expect(json['server'], '1.1.1.1');
    expect(json['addresses'], ['93.184.216.34']);
  });
}
