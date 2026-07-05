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

/// A mock RutOS server seeded with the recorded band/operator fixtures.
RutosRestClient _seededClient() {
  final config = _fixture('test/fixtures/modem_config.json');
  final status = _fixture('test/fixtures/modem_status.json');
  final operators = _fixture('test/fixtures/operators.json');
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
    if (path == '/api/v1/sim_cards/config') {
      return FakeResponse.json(
        200,
        data: {
          'data': [config],
        },
      );
    }
    if (path == '/api/v1/modems/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [status],
        },
      );
    }
    if (path == '/api/v1/modems/scan/status') {
      return FakeResponse.json(200, data: {'data': operators});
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
  test('band-status matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'band-status'});
    expect(jsonDecode(_text(result)), _fixture('test/golden/band_status.json'));
  });

  test('scan-operators matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'scan-operators', 'confirm': true});
    expect(jsonDecode(_text(result)), _fixture('test/golden/operators.json'));
  });

  test('set-band without confirm returns the confirm-required error', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'set-band', 'bands': 'B3'});
    expect(_text(result), contains('disrupts the live system'));
  });
}
