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

/// A mock RutOS server that returns [fixture] (wrapped as a single-item data
/// list) for any non-login request.
RutosRestClient _seededClient(Object fixture) {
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
        'data': [fixture],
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

Future<Object?> _run(String operation, String fixtureName) async {
  final client = _seededClient(_fixture('test/fixtures/$fixtureName.json'));
  final result = await buildTeltonikaRouter(
    client: client,
  ).dispatch({'operation': operation});
  return jsonDecode(_text(result));
}

void main() {
  test('modem-status matches the golden output', () async {
    expect(
      await _run('modem-status', 'modem_detail_status'),
      _fixture('test/golden/modem_detail_status.json'),
    );
  });

  test('antenna-status (per-antenna) matches the golden output', () async {
    expect(
      await _run('antenna-status', 'antenna_status'),
      _fixture('test/golden/antenna_status.json'),
    );
  });

  test('antenna-status (fallback) matches the golden output', () async {
    expect(
      await _run('antenna-status', 'antenna_status_fallback'),
      _fixture('test/golden/antenna_status_fallback.json'),
    );
  });

  test('uplink-status matches the golden output', () async {
    expect(
      await _run('uplink-status', 'uplink_status'),
      _fixture('test/golden/uplink_status.json'),
    );
  });
}
