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
  Map<String, dynamic> usage = const {},
  Map<String, dynamic> failover = const {},
  void Function(String path, String body)? onPut,
  void Function()? onReboot,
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
    if (path == '/api/v1/data_usage/day/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [usage],
        },
      );
    }
    if (path == '/api/v1/failover/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [failover],
        },
      );
    }
    if (request.method == 'PUT' &&
        (path == '/api/v1/data_limit/config' ||
            path == '/api/v1/ping_reboot/config')) {
      onPut?.call(path, request.body);
      return FakeResponse.json(200, data: {'success': true});
    }
    if (path == '/api/v1/system/actions/reboot' && request.method == 'POST') {
      onReboot?.call();
      return FakeResponse.json(200, data: {'success': true});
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
  test('data-usage sums sent and received bytes', () async {
    final client = _client(
      usage: {'tx': 1000, 'rx': 2000, 'period': '2026-06'},
    );
    final json = _json(await _dispatch(client, {'operation': 'data-usage'}));
    expect(json['interval'], 'day');
    expect(json['sent_bytes'], 1000);
    expect(json['received_bytes'], 2000);
    expect(json['total_bytes'], 3000);
    expect(json['period'], '2026-06');
  });

  test('set-data-limit requires limit_mb', () async {
    final result = await _dispatch(_client(), {'operation': 'set-data-limit'});
    expect(_text(result), contains('required'));
  });

  test('set-data-limit rejects a negative limit', () async {
    final result = await _dispatch(_client(), {
      'operation': 'set-data-limit',
      'limit_mb': -1,
    });
    expect(_text(result), contains('0 or greater'));
  });

  test('set-data-limit rejects an out-of-range warning percent', () async {
    final result = await _dispatch(_client(), {
      'operation': 'set-data-limit',
      'limit_mb': 1000,
      'warning_percent': 150,
    });
    expect(_text(result), contains('between 0 and 100'));
  });

  test('set-data-limit applies a cap and warning', () async {
    String? putBody;
    final client = _client(onPut: (_, body) => putBody = body);
    final json = _json(
      await _dispatch(client, {
        'operation': 'set-data-limit',
        'limit_mb': 5000,
        'warning_percent': 90,
      }),
    );
    expect(putBody, contains('"limit_mb":5000'));
    expect(json['enabled'], isTrue);
    expect(json['limit_mb'], 5000);
    expect(json['warning_percent'], 90);
  });

  test('set-data-limit with 0 disables the limit', () async {
    final json = _json(
      await _dispatch(_client(), {
        'operation': 'set-data-limit',
        'limit_mb': 0,
      }),
    );
    expect(json['enabled'], isFalse);
    expect(json['warning_percent'], 80);
  });

  test('failover-status reports state, uptime and default route', () async {
    final client = _client(
      failover: {'status': 'online', 'uptime': 3600, 'interface': 'mob1'},
    );
    final json = _json(
      await _dispatch(client, {'operation': 'failover-status'}),
    );
    expect(json['state'], 'online');
    expect(json['uptime_seconds'], 3600);
    expect(json['default_route'], 'mob1');
  });

  test('set-ping-reboot defaults the host to 8.8.8.8', () async {
    String? putBody;
    final client = _client(onPut: (_, body) => putBody = body);
    final json = _json(
      await _dispatch(client, {'operation': 'set-ping-reboot'}),
    );
    expect(putBody, contains('"host":"8.8.8.8"'));
    expect(json['host'], '8.8.8.8');
    expect(json['enabled'], isTrue);
  });

  test('set-ping-reboot accepts a custom host', () async {
    final json = _json(
      await _dispatch(_client(), {
        'operation': 'set-ping-reboot',
        'host': '1.1.1.1',
      }),
    );
    expect(json['host'], '1.1.1.1');
  });

  test('set-ping-reboot can disable the watchdog with enabled:false', () async {
    String? putBody;
    final client = _client(onPut: (_, body) => putBody = body);
    final json = _json(
      await _dispatch(client, {
        'operation': 'set-ping-reboot',
        'enabled': false,
      }),
    );
    expect(json['enabled'], isFalse);
    // Disabling omits the host from both the PUT body and the echoed result.
    expect(json.containsKey('host'), isFalse);
    expect(putBody, contains('"enabled":false'));
    expect(putBody, isNot(contains('host')));
  });

  test('reboot without confirm is gated', () async {
    final result = await _dispatch(_client(), {'operation': 'reboot'});
    expect(_text(result), contains('disrupts the live system'));
  });

  test('reboot with confirm posts the reboot action', () async {
    var rebooted = false;
    final client = _client(onReboot: () => rebooted = true);
    final result = await _dispatch(client, {
      'operation': 'reboot',
      'confirm': true,
    });
    expect(rebooted, isTrue);
    expect(_text(result), contains('Reboot requested'));
  });
}
