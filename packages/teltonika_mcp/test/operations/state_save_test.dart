import 'dart:convert';
import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:teltonika_mcp/src/operations/state.dart';
import 'package:teltonika_mcp/src/rutos/rest_client.dart';
import 'package:test/test.dart';

String _text(CallToolResult r) => (r.content.first as TextContent).text;

Object _fx(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync());

RutosRestClient _client() {
  final wireless = _fx('config_wireless');
  final system = _fx('config_system');
  final mobile = _fx('config_mobile');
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
    switch (path) {
      case '/api/v1/wireless/config':
        return FakeResponse.json(200, data: wireless);
      case '/api/v1/system/config':
        return FakeResponse.json(200, data: system);
      case '/api/v1/mobile/config':
        return FakeResponse.json(200, data: mobile);
    }
    return FakeResponse(404, body: 'no $path');
  });
  final cfg = ServerConfig(host: 'r', username: 'u', password: 'p');
  return RutosRestClient(
    config: cfg,
    httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
  );
}

Operation _saveOp({String? backupSecret, RutosRestClient? client}) =>
    stateOperations(
      client ?? _client(),
      backupSecret: backupSecret,
    ).firstWhere((o) => o.name == 'save-state');

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('telt_save_test_'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test(
    'writes section files + manifest and encrypts secrets in place',
    () async {
      final op = _saveOp(backupSecret: 'pw');
      final result = await op.handler({
        'path': '${tmp.path}/b',
        'sections': 'wireless,system,mobile',
      });
      final text = _text(result);
      expect(text, isNot(startsWith('Error:')), reason: text);

      final json = jsonDecode(text) as Map<String, dynamic>;
      expect(json['encrypted'], isTrue);
      expect(json['total_sections'], 3);
      // wpa_psk + key (wireless) + pin (mobile) = 3; system password is hashed.
      expect(json['total_encrypted_fields'], 3);

      for (final name in ['wireless', 'system', 'mobile', 'manifest']) {
        expect(
          File('${tmp.path}/b/$name.yaml').existsSync(),
          isTrue,
          reason: '$name.yaml should exist',
        );
      }

      final wireless = File('${tmp.path}/b/wireless.yaml').readAsStringSync();
      expect(wireless, contains('ENC[v1:'));
      expect(wireless, isNot(contains('s3cr3t-home-psk')));
      expect(wireless, contains('TCR-Home')); // ssid stays plaintext

      // An already-hashed password passes through verbatim, never encrypted.
      final system = File('${tmp.path}/b/system.yaml').readAsStringSync();
      expect(system, contains(r'$6$'));
      expect(system, isNot(contains('ENC[v1:')));
    },
  );

  test(
    'refuses to back up secrets when no backup secret is configured',
    () async {
      final op = _saveOp(); // no secret
      final result = await op.handler({
        'path': '${tmp.path}/b',
        'sections': 'wireless',
      });
      final text = _text(result);
      expect(text, startsWith('Error:'));
      expect(text, contains('backup secret'));
      expect(
        Directory('${tmp.path}/b').existsSync(),
        isFalse,
        reason: 'nothing should be written when refusing',
      );
    },
  );

  test(
    'backs up a secret-free (hashed-only) subset without a secret',
    () async {
      final op = _saveOp(); // no secret
      final result = await op.handler({
        'path': '${tmp.path}/b',
        'sections': 'system',
      });
      final text = _text(result);
      expect(text, isNot(startsWith('Error:')), reason: text);
      final json = jsonDecode(text) as Map<String, dynamic>;
      expect(json['encrypted'], isFalse);
      expect(json['total_encrypted_fields'], 0);
      expect(File('${tmp.path}/b/system.yaml').existsSync(), isTrue);
      expect(File('${tmp.path}/b/wireless.yaml').existsSync(), isFalse);
    },
  );

  test('refuses a non-empty directory unless overwrite is set', () async {
    final target = Directory('${tmp.path}/b')..createSync(recursive: true);
    File('${target.path}/old.txt').writeAsStringSync('x');
    final op = _saveOp(backupSecret: 'pw');

    final blocked = await op.handler({
      'path': target.path,
      'sections': 'wireless',
    });
    expect(_text(blocked), startsWith('Error:'));
    expect(_text(blocked), contains('not empty'));

    final ok = await op.handler({
      'path': target.path,
      'sections': 'wireless',
      'overwrite': true,
    });
    expect(_text(ok), isNot(startsWith('Error:')), reason: _text(ok));
  });

  test('rejects an unknown section', () async {
    final op = _saveOp(backupSecret: 'pw');
    final result = await op.handler({
      'path': '${tmp.path}/b',
      'sections': 'bogus',
    });
    expect(_text(result), contains('Unknown section'));
  });

  test('rejects a path traversal', () async {
    final op = _saveOp(backupSecret: 'pw');
    final result = await op.handler({
      'path': '../escape',
      'sections': 'wireless',
    });
    expect(_text(result), contains('Invalid path'));
  });

  test('reports a missing connection when unconfigured', () async {
    final op = stateOperations(
      null,
      backupSecret: 'pw',
    ).firstWhere((o) => o.name == 'save-state');
    final result = await op.handler({'path': '${tmp.path}/b'});
    expect(_text(result), startsWith('Error:'));
    expect(_text(result), contains('not configured'));
  });

  test(
    'stores only the config payload, unwrapping a response envelope',
    () async {
      const enveloped = {
        'success': true,
        'data': {'PermitRootLogin': 'off', 'Port': '22'},
      };
      const bare = {'enabled': '1', 'server': 'pool.ntp.org'};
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
        switch (path) {
          case '/api/v1/dropbear/config':
            return FakeResponse.json(200, data: enveloped);
          case '/api/v1/ntpclient/config':
            return FakeResponse.json(200, data: bare);
        }
        return FakeResponse(404, body: 'no $path');
      });
      final cfg = ServerConfig(host: 'r', username: 'u', password: 'p');
      final client = RutosRestClient(
        config: cfg,
        httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
      );
      final op = _saveOp(client: client);
      final result = await op.handler({
        'path': '${tmp.path}/b',
        'sections': 'dropbear,ntpclient',
      });
      expect(_text(result), isNot(startsWith('Error:')), reason: _text(result));

      // Enveloped section: only the inner payload is stored (no envelope wrapper).
      final dropbear = File('${tmp.path}/b/dropbear.yaml').readAsStringSync();
      expect(dropbear, contains('PermitRootLogin'));
      expect(dropbear, contains('Port'));
      expect(dropbear, isNot(contains('success')));
      expect(dropbear, isNot(startsWith('data:')));

      // Bare section: stored verbatim.
      final ntp = File('${tmp.path}/b/ntpclient.yaml').readAsStringSync();
      expect(ntp, contains('server: pool.ntp.org'));
    },
  );

  test(
    'with backup-root set, allows inside-root and rejects outside-root',
    () async {
      final root = Directory.systemTemp.createTempSync('telt_save_root_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final op = stateOperations(
        _client(),
        backupSecret: 'pw',
        backupRoot: root.path,
      ).firstWhere((o) => o.name == 'save-state');

      final inside = await op.handler({
        'path': '${root.path}/backup',
        'sections': 'wireless',
      });
      expect(_text(inside), isNot(startsWith('Error:')), reason: _text(inside));

      final outside = await op.handler({
        'path': '${tmp.path}/elsewhere',
        'sections': 'wireless',
      });
      expect(_text(outside), startsWith('Error:'));
      expect(_text(outside), contains('backup root'));
    },
  );
}
