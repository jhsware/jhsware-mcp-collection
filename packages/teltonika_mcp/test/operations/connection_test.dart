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
  Map<String, dynamic> interfaceConfig = const {},
  List<dynamic> wireless = const [],
  void Function(String body)? onPut,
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
    if (path == '/api/v1/interfaces/config') {
      return FakeResponse.json(
        200,
        data: {
          'data': [interfaceConfig],
        },
      );
    }
    if (path == '/api/v1/interfaces/config/mobile' && request.method == 'PUT') {
      onPut?.call(request.body);
      return FakeResponse.json(200, data: {'success': true});
    }
    if (path == '/api/v1/wireless/status') {
      return FakeResponse.json(200, data: {'data': wireless});
    }
    if (path == '/api/v1/wireless/config' && request.method == 'PUT') {
      onPut?.call(request.body);
      return FakeResponse.json(200, data: {'success': true});
    }
    return FakeResponse(404, body: 'unexpected ${request.method} $path');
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
  group('connection mode', () {
    test('connection-mode-status reports mode and target MAC', () async {
      final client = _client(
        interfaceConfig: {'mode': 'passthrough', 'mac': 'AA:BB:CC:DD:EE:FF'},
      );
      final json = _json(
        await _dispatch(client, {'operation': 'connection-mode-status'}),
      );
      expect(json['mode'], 'passthrough');
      expect(json['target_mac'], 'AA:BB:CC:DD:EE:FF');
    });

    test('set-connection-mode requires a mode', () async {
      final result = await _dispatch(_client(), {
        'operation': 'set-connection-mode',
        'confirm': true,
      });
      expect(_text(result), contains('required'));
    });

    test('set-connection-mode rejects an invalid mode', () async {
      final result = await _dispatch(_client(), {
        'operation': 'set-connection-mode',
        'mode': 'turbo',
        'confirm': true,
      });
      expect(_text(result), contains('Invalid mode'));
    });

    test('passthrough without a MAC is rejected', () async {
      final result = await _dispatch(_client(), {
        'operation': 'set-connection-mode',
        'mode': 'passthrough',
        'confirm': true,
      });
      expect(_text(result), contains('target MAC is required'));
    });

    test('passthrough with a MAC applies then reads back', () async {
      String? putBody;
      final client = _client(
        interfaceConfig: {'mode': 'passthrough', 'mac': 'AA:BB:CC:DD:EE:FF'},
        onPut: (body) => putBody = body,
      );
      final json = _json(
        await _dispatch(client, {
          'operation': 'set-connection-mode',
          'mode': 'passthrough',
          'mac': 'AA:BB:CC:DD:EE:FF',
          'confirm': true,
        }),
      );
      expect(putBody, contains('"mode":"passthrough"'));
      expect(putBody, contains('"mac":"AA:BB:CC:DD:EE:FF"'));
      expect(json['mode'], 'passthrough');
      expect(json['target_mac'], 'AA:BB:CC:DD:EE:FF');
    });

    test('nat mode does not require a MAC', () async {
      String? putBody;
      final client = _client(
        interfaceConfig: {'mode': 'nat'},
        onPut: (body) => putBody = body,
      );
      final json = _json(
        await _dispatch(client, {
          'operation': 'set-connection-mode',
          'mode': 'nat',
          'confirm': true,
        }),
      );
      expect(putBody, contains('"mode":"nat"'));
      expect(json['mode'], 'nat');
    });

    test('set-connection-mode without confirm is gated', () async {
      final result = await _dispatch(_client(), {
        'operation': 'set-connection-mode',
        'mode': 'nat',
      });
      expect(_text(result), contains('disrupts the live system'));
    });
  });

  group('wifi', () {
    test('wifi-status lists the radios', () async {
      final client = _client(
        wireless: [
          {
            'band': '2g',
            'ssid': 'S',
            'enabled': true,
            'channel': 6,
            'clients': 1,
          },
        ],
      );
      final json = _json(await _dispatch(client, {'operation': 'wifi-status'}));
      final radios = json['radios'] as List;
      expect(radios, hasLength(1));
      expect((radios.first as Map)['band'], '2g');
      expect((radios.first as Map)['ssid'], 'S');
    });

    test('set-wifi requires a radio', () async {
      final result = await _dispatch(_client(), {
        'operation': 'set-wifi',
        'confirm': true,
      });
      expect(_text(result), contains('required'));
    });

    test('set-wifi rejects an invalid radio', () async {
      final result = await _dispatch(_client(), {
        'operation': 'set-wifi',
        'radio': '6g',
        'confirm': true,
      });
      expect(_text(result), contains('Invalid radio'));
    });

    test('set-wifi with no change is rejected', () async {
      final result = await _dispatch(_client(), {
        'operation': 'set-wifi',
        'radio': '2g',
        'confirm': true,
      });
      expect(_text(result), contains('Nothing to change'));
    });

    test('set-wifi can disable a radio', () async {
      String? putBody;
      final client = _client(onPut: (body) => putBody = body);
      final json = _json(
        await _dispatch(client, {
          'operation': 'set-wifi',
          'radio': '5g',
          'enabled': false,
          'confirm': true,
        }),
      );
      expect(putBody, contains('"radio":"5g"'));
      expect(putBody, contains('"enabled":false'));
      expect((json['applied'] as Map)['enabled'], isFalse);
    });

    test('set-wifi never echoes the password back', () async {
      String? putBody;
      final client = _client(onPut: (body) => putBody = body);
      final result = await _dispatch(client, {
        'operation': 'set-wifi',
        'radio': '2g',
        'ssid': 'New',
        'password': 'topsecret',
        'confirm': true,
      });
      // The password is sent to the device but never returned in the result.
      expect(putBody, contains('topsecret'));
      expect(_text(result), isNot(contains('topsecret')));
      expect((_json(result)['applied'] as Map)['password'], '***');
    });
  });
}
