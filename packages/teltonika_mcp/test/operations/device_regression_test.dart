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

/// A mock RutOS server seeded with the recorded device/firmware/ping fixtures.
RutosRestClient _seededClient() {
  final device = _fixture('test/fixtures/device_status.json');
  final firmware = _fixture('test/fixtures/firmware_status.json');
  final ping = _fixture('test/fixtures/ping.json');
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
    if (path == '/api/v1/firmware/device/status') {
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
    return FakeResponse(404, body: 'unexpected $path');
  });
  final cfg = ServerConfig(host: 'router.local', username: 'u', password: 'p');
  return RutosRestClient(
    config: cfg,
    httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
  );
}

void main() {
  test('device-status matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'device-status'});
    expect(
      jsonDecode(_text(result)),
      _fixture('test/golden/device_status.json'),
    );
  });

  test('firmware-status matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'firmware-status'});
    expect(
      jsonDecode(_text(result)),
      _fixture('test/golden/firmware_status.json'),
    );
  });

  test('ping matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'ping'});
    expect(jsonDecode(_text(result)), _fixture('test/golden/ping.json'));
  });
}
