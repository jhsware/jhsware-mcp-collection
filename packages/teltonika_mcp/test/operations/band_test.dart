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
  Map<String, dynamic> config = const {},
  Map<String, dynamic> status = const {'band': 'B3'},
  List<dynamic> operators = const [],
  Map<String, dynamic> sim = const {},
  void Function(String body)? onPut,
  FakeResponse? configGetResponse,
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
    // Band lock / operator selection is per-SIM config (sim_cards/config).
    if (path == '/api/v1/sim_cards/config') {
      if (request.method == 'PUT') {
        onPut?.call(request.body);
        return FakeResponse.json(200, data: {'success': true});
      }
      return configGetResponse ??
          FakeResponse.json(
            200,
            data: {
              'data': [config],
            },
          );
    }
    if (path == '/api/v1/sim_cards/status') {
      return FakeResponse.json(
        200,
        data: {
          'data': [sim],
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
    // Operator scan results (GET /modems/scan/status).
    if (path == '/api/v1/modems/scan/status') {
      return FakeResponse.json(200, data: {'data': operators});
    }
    return FakeResponse(404, body: 'unexpected $path');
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
  test('band-status reports selection, locked bands and active band', () async {
    final client = _client(
      config: {
        'band_selection': 'manual',
        'bands': ['B3', 'B7'],
      },
      status: {'band': 'B3'},
    );
    final json = _json(await _dispatch(client, {'operation': 'band-status'}));
    expect(json['band_selection'], 'manual');
    expect(json['locked_bands'], ['B3', 'B7']);
    expect(json['active_band'], 'B3');
  });

  test(
    'band-status degrades when the SIM config endpoint is unavailable',
    () async {
      // If sim_cards/config is not available (404/501), band-status still
      // returns the active band from modems/status plus a note.
      final client = _client(
        status: {'band': 'B3'},
        configGetResponse: FakeResponse(501, body: 'not implemented'),
      );
      final json = _json(await _dispatch(client, {'operation': 'band-status'}));
      expect(json['active_band'], 'B3');
      expect(json['band_selection'], isNull);
      expect(json['locked_bands'], isEmpty);
      expect(json['note'], contains('501'));
    },
  );

  test('sim-status reports SIM state and redacts the ICCID', () async {
    final client = _client(
      sim: {
        'state': 'inserted',
        'active': true,
        'slot': '1',
        'operator': 'Telia',
        'pin_state': 'disabled',
        'iccid': '8946000000000000001',
      },
    );
    final json = _json(await _dispatch(client, {'operation': 'sim-status'}));
    expect(
      _text(await _dispatch(client, {'operation': 'sim-status'})),
      isNot(contains('8946000000000000001')),
    );
    expect(json['state'], 'inserted');
    expect(json['active'], isTrue);
    expect(json['operator'], 'Telia');
    expect(json['iccid'], '***');
  });

  test('set-band requires the bands parameter', () async {
    final result = await _dispatch(_client(), {
      'operation': 'set-band',
      'confirm': true,
    });
    expect(_text(result), contains('required'));
  });

  test('set-band rejects an invalid band token', () async {
    final result = await _dispatch(_client(), {
      'operation': 'set-band',
      'bands': 'X9',
      'confirm': true,
    });
    expect(_text(result), contains('Invalid bands'));
  });

  test('set-band applies a manual lock then reads back', () async {
    String? putBody;
    final client = _client(
      config: {
        'band_selection': 'manual',
        'bands': ['B3', 'B7'],
      },
      onPut: (body) => putBody = body,
    );
    final json = _json(
      await _dispatch(client, {
        'operation': 'set-band',
        'bands': 'B3, B7',
        'confirm': true,
      }),
    );
    expect(putBody, contains('"band_selection":"manual"'));
    expect(putBody, contains('"bands":["B3","B7"]'));
    expect(json['locked_bands'], ['B3', 'B7']);
  });

  test('set-band auto clears the lock', () async {
    String? putBody;
    final client = _client(
      config: {'band_selection': 'auto', 'bands': <String>[]},
      onPut: (body) => putBody = body,
    );
    final json = _json(
      await _dispatch(client, {
        'operation': 'set-band',
        'bands': 'auto',
        'confirm': true,
      }),
    );
    expect(putBody, contains('"band_selection":"auto"'));
    expect(json['band_selection'], 'auto');
    expect(json['locked_bands'], isEmpty);
  });

  test('scan-operators lists the visible operators', () async {
    final client = _client(
      operators: [
        {'name': 'Telia', 'code': '24001', 'status': 'available'},
        {'name': 'Tele2', 'code': '24007', 'status': 'forbidden'},
      ],
    );
    final json = _json(
      await _dispatch(client, {'operation': 'scan-operators', 'confirm': true}),
    );
    final operators = json['operators'] as List;
    expect(operators, hasLength(2));
    expect((operators.first as Map)['name'], 'Telia');
    expect((operators.first as Map)['code'], '24001');
  });

  test('set-operator requires operator_code', () async {
    final result = await _dispatch(_client(), {
      'operation': 'set-operator',
      'confirm': true,
    });
    expect(_text(result), contains('required'));
  });

  test('set-operator applies a manual selection then reads back', () async {
    String? putBody;
    final client = _client(
      config: {'operator_selection': 'manual', 'operator_code': '24001'},
      onPut: (body) => putBody = body,
    );
    final json = _json(
      await _dispatch(client, {
        'operation': 'set-operator',
        'operator_code': '24001',
        'confirm': true,
      }),
    );
    expect(putBody, contains('"operator_selection":"manual"'));
    expect(putBody, contains('"operator_code":"24001"'));
    expect(json['operator_code'], '24001');
  });

  test('a disruptive band op without confirm is gated', () async {
    final result = await _dispatch(_client(), {
      'operation': 'set-band',
      'bands': 'B3',
    });
    expect(_text(result), contains('disrupts the live system'));
  });
}
