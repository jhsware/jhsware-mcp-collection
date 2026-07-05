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

/// A mock RutOS server seeded with the recorded system-log fixture.
RutosRestClient _seededClient() {
  final log = _fixture('test/fixtures/system_log.json');
  final fake = FakeHttpClient.handler((request) {
    if (request.url.path == '/api/login') {
      return FakeResponse.json(
        200,
        data: {
          'data': {'token': 't', 'expires': 299},
        },
      );
    }
    return FakeResponse.json(200, data: log);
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
  test('system-log matches the golden output', () async {
    final result = await buildTeltonikaRouter(
      client: _seededClient(),
    ).dispatch({'operation': 'system-log'});
    expect(jsonDecode(_text(result)), _fixture('test/golden/system_log.json'));
  });
}
