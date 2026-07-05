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

/// A mock RutOS server seeded with the recorded interface/wireless fixtures.
RutosRestClient _seededClient() {
  final interfaceConfig = _fixture('test/fixtures/interface_config.json');
  final wireless = _fixture('test/fixtures/wireless.json');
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
    if (path == '/api/v1/interfaces/config') {
      return FakeResponse.json(
        200,
        data: {
          'data': [interfaceConfig],
        },
      );
    }
    if (path == '/api/v1/wireless/status') {
      return FakeResponse.json(200, data: {'data': wireless});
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
  test('connection-mode-status matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'connection-mode-status'});
    expect(
      jsonDecode(_text(result)),
      _fixture('test/golden/connection_mode_status.json'),
    );
  });

  test('wifi-status matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'wifi-status'});
    expect(jsonDecode(_text(result)), _fixture('test/golden/wifi_status.json'));
  });

  test(
    'set-connection-mode without confirm returns the confirm-required error',
    () async {
      final result = await buildTeltonikaRouter(
        client: _seededClient(),
      ).dispatch({'operation': 'set-connection-mode', 'mode': 'nat'});
      expect(_text(result), contains('disrupts the live system'));
    },
  );
}
