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

/// Builds a client whose non-login responses come from [handler].
RutosRestClient _mockClient(FakeResponse Function(RecordedRequest) handler) {
  final fake = FakeHttpClient.handler((request) {
    if (request.url.path == '/api/login') {
      return FakeResponse.json(
        200,
        data: {
          'data': {'token': 't', 'expires': 299},
        },
      );
    }
    return handler(request);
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

FakeResponse _wrap(Map<String, dynamic> object) => FakeResponse.json(
  200,
  data: {
    'data': [object],
  },
);

Future<CallToolResult> _dispatch(RutosRestClient client, String operation) =>
    buildTeltonikaRouter(client: client).dispatch({'operation': operation});

void main() {
  group('modem-status', () {
    test(
      'redacts identifiers and surfaces registration / network identity',
      () async {
        final client = _mockClient(
          (_) => _wrap({
            'sim_state': 'inserted',
            'registration': 'registered',
            'connstate': 'connected',
            'conntype': '4G (LTE)',
            'operator': 'Telia',
            'opstate': 'registered',
            'apn': 'online',
            'wan_ip': '100.64.0.1',
            'session_uptime': 3600,
            'imei': '350000000000001',
            'iccid': '8946000000000000001',
            'imsi': '240010000000001',
          }),
        );

        final result = await _dispatch(client, 'modem-status');
        final text = _text(result);
        // Raw identifiers must never reach the output.
        expect(text, isNot(contains('350000000000001')));
        expect(text, isNot(contains('8946000000000000001')));
        expect(text, isNot(contains('240010000000001')));

        final json = _json(result);
        expect((json['identifiers'] as Map)['imei'], '***');
        expect((json['identifiers'] as Map)['iccid'], '***');
        expect((json['identifiers'] as Map)['imsi'], '***');
        expect(json['sim_state'], 'inserted');
        expect(json['connection_state'], 'connected');
        expect((json['network'] as Map)['operator'], 'Telia');
        expect(json['wan_ip'], '100.64.0.1');
      },
    );

    test('without a connection reports not-configured', () async {
      final result = await buildTeltonikaRouter().dispatch({
        'operation': 'modem-status',
      });
      expect(_text(result), contains('not configured'));
    });
  });

  group('antenna-status', () {
    test('reports per-antenna RSRP with delta, balance and ratings', () async {
      final client = _mockClient(
        (_) => _wrap({'rsrp0': -95, 'rsrp1': -101, 'mimo': '2x2'}),
      );
      final json = _json(await _dispatch(client, 'antenna-status'));
      expect(json['per_antenna'], true);
      expect((json['main'] as Map)['value'], -95);
      expect((json['main'] as Map)['rating'], 'good');
      expect((json['aux'] as Map)['value'], -101);
      expect(json['delta_db'], 6);
      expect(json['balance'], 'slightly imbalanced');
    });

    test(
      'falls back to overall metrics when per-antenna data is absent',
      () async {
        final client = _mockClient((_) => _wrap({'rsrp': -108, 'sinr': 8}));
        final json = _json(await _dispatch(client, 'antenna-status'));
        expect(json['per_antenna'], false);
        expect(json['note'], contains('overall'));
        expect((json['rsrp'] as Map)['rating'], 'fair');
        expect((json['sinr'] as Map)['rating'], 'fair');
      },
    );
  });

  group('uplink-status', () {
    test('parses interface, IP, gateway, DNS and counters', () async {
      final client = _mockClient(
        (_) => _wrap({
          'interface': 'mob1s1a1',
          'status': 'connected',
          'wan_ip': '100.64.0.1',
          'gateway': '100.64.0.254',
          'dns': ['8.8.8.8'],
          'uptime': 3600,
          'rx_bytes': 10,
          'tx_bytes': 20,
        }),
      );
      final json = _json(await _dispatch(client, 'uplink-status'));
      expect(json['interface'], 'mob1s1a1');
      expect(json['connection_state'], 'connected');
      expect(json['wan_ip'], '100.64.0.1');
      expect(json['gateway'], '100.64.0.254');
      expect(json['dns'], ['8.8.8.8']);
      expect(json['uptime_seconds'], 3600);
      expect((json['counters'] as Map)['rx_bytes'], 10);
    });

    test('maps a router HTTP error to an actionable result', () async {
      final client = _mockClient((_) => FakeResponse(500, body: 'boom'));
      final result = await _dispatch(client, 'uplink-status');
      expect(_text(result), contains('HTTP 500'));
    });

    test('selects the WAN interface from a multi-interface list', () async {
      // Live TCR100 regression: the interface list starts with LAN-side
      // bridges; picking the first entry reported "guest" as the uplink.
      final client = _mockClient(
        (_) => FakeResponse.json(
          200,
          data: {
            'data': [
              {'name': 'guest', 'up': false},
              {'name': 'lan', 'up': true, 'ipaddr': '192.168.1.1'},
              {
                'name': 'mob1s1a1',
                'up': true,
                'ipaddr': '100.64.0.1',
                'gateway': '100.64.0.254',
              },
            ],
          },
        ),
      );
      final json = _json(await _dispatch(client, 'uplink-status'));
      expect(json['interface'], 'mob1s1a1');
      expect(json['connection_state'], 'up');
      expect(json['wan_ip'], '100.64.0.1');
    });
  });
}
