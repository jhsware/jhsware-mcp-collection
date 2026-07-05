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

/// Builds a client whose modem endpoint is scripted by [modems]; login always
/// succeeds.
RutosRestClient _mockClient(FakeResponse Function(RecordedRequest) modems) {
  final fake = FakeHttpClient.handler((request) {
    if (request.url.path == '/api/login') {
      return FakeResponse.json(
        200,
        data: {
          'data': {'token': 't', 'expires': 299},
        },
      );
    }
    return modems(request);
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

Future<CallToolResult> _dispatch(
  RutosRestClient client,
  Map<String, dynamic> args,
) => buildTeltonikaRouter(client: client).dispatch(args);

void main() {
  test('signal-status normalizes metrics and derives ratings', () async {
    final client = _mockClient(
      (_) => FakeResponse.json(
        200,
        data: {
          'data': [
            {
              'rsrp': -95,
              'rsrq': -11,
              'sinr': 15,
              'rssi': -67,
              'operator': 'Telia',
              'band': 'B3',
              'cellid': 'C1',
              'conntype': '4G (LTE)',
            },
          ],
        },
      ),
    );

    final json = _json(await _dispatch(client, {'operation': 'signal-status'}));
    expect((json['signal'] as Map)['rsrp'], {
      'value': -95,
      'unit': 'dBm',
      'rating': 'good',
    });
    expect((json['network'] as Map)['operator'], 'Telia');
    expect((json['network'] as Map)['band'], 'B3');
  });

  test('signal-sample honors samples and aggregates min/max/avg', () async {
    var calls = 0;
    final client = _mockClient((_) {
      calls++;
      return FakeResponse.json(
        200,
        data: {
          'data': [
            {'rsrp': -100, 'sinr': 10},
          ],
        },
      );
    });

    final json = _json(
      await _dispatch(client, {
        'operation': 'signal-sample',
        'samples': 4,
        'interval_ms': 0,
      }),
    );

    expect(calls, 4);
    expect(json['collected_samples'], 4);
    final summary = json['summary'] as Map<String, dynamic>;
    expect((summary['rsrp'] as Map)['avg'], -100);
    expect((summary['sinr'] as Map)['min'], 10);
    expect((summary['sinr'] as Map)['max'], 10);
  });

  test('signal-sample clamps the requested sample count', () async {
    var calls = 0;
    final client = _mockClient((_) {
      calls++;
      return FakeResponse.json(
        200,
        data: {
          'data': [
            {'rsrp': -90},
          ],
        },
      );
    });

    await _dispatch(client, {
      'operation': 'signal-sample',
      'samples': 0,
      'interval_ms': 0,
    });
    expect(calls, 1, reason: 'a request for 0 samples is clamped up to 1');
  });

  test('serving-cell returns the cell identity fields', () async {
    final client = _mockClient(
      (_) => FakeResponse.json(
        200,
        data: {
          'data': [
            {
              'id': 'm1',
              'cellid': 'C1',
              'band': 'B3',
              'conntype': '4G (LTE)',
              'operator': 'Telia',
            },
          ],
        },
      ),
    );

    final json = _json(await _dispatch(client, {'operation': 'serving-cell'}));
    expect(json['modem_id'], 'm1');
    expect(json['cell_id'], 'C1');
    expect(json['band'], 'B3');
  });

  test('an empty modem list yields an actionable error', () async {
    final client = _mockClient(
      (_) => FakeResponse.json(200, data: {'data': []}),
    );
    final result = await _dispatch(client, {'operation': 'signal-status'});
    expect(_text(result), contains('No modem'));
  });

  test('a router HTTP error is mapped to an actionable result', () async {
    final client = _mockClient((_) => FakeResponse(500, body: 'boom'));
    final result = await _dispatch(client, {'operation': 'signal-status'});
    expect(_text(result), contains('HTTP 500'));
  });
}
