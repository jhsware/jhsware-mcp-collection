@Tags(['regression'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:teltonika_mcp/src/rutos/rest_client.dart';
import 'package:teltonika_mcp/teltonika_mcp.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

Object _fixture(String path) => jsonDecode(File(path).readAsStringSync());

/// A mock RutOS server seeded with the recorded modem-status fixture.
RutosRestClient _seededClient() {
  final modem = _fixture('test/fixtures/modem_status.json');
  final fake = FakeHttpClient.handler((request) {
    if (request.url.path == '/api/login') {
      return FakeResponse.json(
        200,
        data: {
          'data': {'token': 't', 'expires': 299},
        },
      );
    }
    return FakeResponse.json(
      200,
      data: {
        'data': [modem],
      },
    );
  });
  final config = ServerConfig(
    host: 'router.local',
    username: 'u',
    password: 'p',
  );
  return RutosRestClient(
    config: config,
    httpClient: JsonHttpClient(baseUrl: config.baseUrl, httpClient: fake),
  );
}

void main() {
  test('signal-status matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'signal-status'});
    expect(
      jsonDecode(_text(result)),
      _fixture('test/golden/signal_status.json'),
    );
  });

  test('serving-cell matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'serving-cell'});
    expect(
      jsonDecode(_text(result)),
      _fixture('test/golden/serving_cell.json'),
    );
  });

  test('signal-sample over the fixture yields a stable summary', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'signal-sample', 'samples': 3, 'interval_ms': 0});
    final json = jsonDecode(_text(result)) as Map<String, dynamic>;
    expect(json['collected_samples'], 3);
    final summary = json['summary'] as Map<String, dynamic>;
    expect((summary['rsrp'] as Map)['avg'], -95);
    expect((summary['sinr'] as Map)['avg'], 15);
  });
}
