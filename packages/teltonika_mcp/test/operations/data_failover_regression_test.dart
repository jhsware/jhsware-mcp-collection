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

/// A mock RutOS server seeded with the recorded data-usage/failover fixtures.
RutosRestClient _seededClient() {
  final usage = _fixture('test/fixtures/data_usage.json');
  final failover = _fixture('test/fixtures/failover_status.json');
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
    return FakeResponse(404, body: 'unexpected $path');
  });
  final cfg = ServerConfig(host: 'router.local', username: 'u', password: 'p');
  return RutosRestClient(
    config: cfg,
    httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
  );
}

void main() {
  test('data-usage matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'data-usage'});
    expect(jsonDecode(_text(result)), _fixture('test/golden/data_usage.json'));
  });

  test('failover-status matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'failover-status'});
    expect(
      jsonDecode(_text(result)),
      _fixture('test/golden/failover_status.json'),
    );
  });

  test('reboot without confirm returns the confirm-required error', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'reboot'});
    expect(_text(result), contains('disrupts the live system'));
  });
}
