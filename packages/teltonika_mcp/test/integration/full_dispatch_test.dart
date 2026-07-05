@Tags(['integration'])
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

Object _fx(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync());

/// A single mock RutOS server wired to every endpoint the operations use,
/// seeded from the recorded fixtures. Reads return fixtures; mutations succeed.
RutosRestClient _server() {
  final modemStatus = _fx('modem_status');
  final modemConfig = _fx('modem_config');
  final operators = _fx('operators');
  final interfaceConfig = _fx('interface_config');
  final wireless = _fx('wireless');
  final dataUsage = _fx('data_usage');
  final failover = _fx('failover_status');
  final device = _fx('device_status');
  final firmware = _fx('firmware_status');
  final ping = _fx('ping');
  final systemLog = _fx('system_log');
  final uplink = _fx('uplink_status');

  FakeResponse list(Object item) => FakeResponse.json(
    200,
    data: {
      'data': [item],
    },
  );
  final ok = FakeResponse.json(200, data: {'success': true});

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
      case '/api/v1/modems/status':
        return list(modemStatus);
      case '/api/v1/modems/scan/status':
        return FakeResponse.json(200, data: {'data': operators});
      case '/api/v1/sim_cards/config':
        return request.method == 'PUT' ? ok : list(modemConfig);
      case '/api/v1/sim_cards/status':
        return list(modemStatus);
      case '/api/v1/interfaces/config':
        return list(interfaceConfig);
      case '/api/v1/interfaces/config/mobile':
        return ok;
      case '/api/v1/wireless/status':
        return FakeResponse.json(200, data: {'data': wireless});
      case '/api/v1/wireless/config':
        return ok;
      case '/api/v1/system/config':
        // A backup section that carries a plaintext secret, to exercise the
        // save-state encryption / refuse-without-secret paths end-to-end.
        return request.method == 'PUT'
            ? ok
            : FakeResponse.json(
                200,
                data: {
                  'data': [
                    {'password': 'plain-secret', 'hostname': 'router'},
                  ],
                },
              );
      case '/api/v1/data_usage/day/status':
        return list(dataUsage);
      case '/api/v1/data_limit/config':
        return request.method == 'PUT' ? ok : list(dataUsage);
      case '/api/v1/failover/status':
        return list(failover);
      case '/api/v1/ping_reboot/config':
        return ok;
      case '/api/v1/system/actions/reboot':
        return ok;
      case '/api/v1/system/device/status':
        return list(device);
      case '/api/v1/system/device/usage/status':
        return list(device);
      case '/api/v1/firmware/device/status':
        return list(firmware);
      case '/api/v1/firmware/device/updates/status':
        return list(firmware);
      case '/api/v1/diagnostics/actions/ping':
        return list(ping);
      case '/api/v1/diagnostics/actions/traceroute':
        return FakeResponse.json(
          200,
          data: {
            'data': [
              {'hops': <dynamic>[]},
            ],
          },
        );
      case '/api/v1/diagnostics/actions/nslookup':
        return FakeResponse.json(
          200,
          data: {
            'data': [
              {'addresses': <dynamic>[]},
            ],
          },
        );
      case '/api/v1/events_log/config/system':
        return FakeResponse.json(200, data: systemLog);
      case '/api/v1/interfaces/status':
        return list(uplink);
    }
    return FakeResponse(404, body: 'unexpected ${request.method} $path');
  });

  final cfg = ServerConfig(host: 'router.local', username: 'u', password: 'p');
  return RutosRestClient(
    config: cfg,
    httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
  );
}

Future<CallToolResult> _dispatch(Map<String, dynamic> args) =>
    buildTeltonikaRouter(client: _server()).dispatch(args);

/// Valid arguments for the happy path of every device-backed operation.
///
/// The filesystem-backed state operations need a target directory, so their
/// entries are added at runtime in [main] (see `happyPath`).
const Map<String, Map<String, dynamic>> _baseHappyPath = {
  'signal-status': {},
  'signal-sample': {'samples': 1, 'interval_ms': 0},
  'serving-cell': {},
  'band-status': {},
  'sim-status': {},
  'set-band': {'bands': 'B3', 'confirm': true},
  'scan-operators': {'confirm': true},
  'set-operator': {'operator_code': '24001', 'confirm': true},
  'connection-mode-status': {},
  'set-connection-mode': {
    'mode': 'passthrough',
    'mac': 'AA:BB:CC:DD:EE:FF',
    'confirm': true,
  },
  'wifi-status': {},
  'set-wifi': {'radio': '2g', 'enabled': true, 'confirm': true},
  'data-usage': {},
  'set-data-limit': {'limit_mb': 1000},
  'failover-status': {},
  'set-ping-reboot': {'host': '8.8.8.8'},
  'reboot': {'confirm': true},
  'device-status': {},
  'firmware-status': {},
  'ping': {},
  'traceroute': {'host': '8.8.8.8'},
  'nslookup': {'host': 'example.com'},
  'system-log': {},
  'modem-status': {},
  'antenna-status': {},
  'uplink-status': {},
};

void main() {
  final backupDir = Directory.systemTemp.createTempSync('teltonika_dispatch_');
  tearDownAll(() {
    if (backupDir.existsSync()) backupDir.deleteSync(recursive: true);
  });

  // An unencrypted backup the restore-state dry-run can read. The `wireless`
  // section from the mock holds no secrets, so no backup secret is needed.
  setUpAll(() async {
    await _dispatch({
      'operation': 'save-state',
      'path': '${backupDir.path}/restore_src',
      'sections': 'wireless',
      'overwrite': true,
    });
  });

  // The full happy-path map, including the filesystem-backed state operations.
  final happyPath = <String, Map<String, dynamic>>{
    ..._baseHappyPath,
    'save-state': {
      'path': '${backupDir.path}/save_out',
      'sections': 'wireless',
      'overwrite': true,
    },
    'restore-state': {'path': '${backupDir.path}/restore_src', 'dry_run': true},
  };

  test('every operation has a happy-path entry', () {
    expect(happyPath.keys.toSet(), teltonikaOperations.toSet());
  });

  group('happy path', () {
    for (final operation in teltonikaOperations) {
      test('$operation succeeds against the mock server', () async {
        final args = <String, dynamic>{
          'operation': operation,
          ...?happyPath[operation],
        };
        final result = await _dispatch(args);
        expect(
          _text(result),
          isNot(startsWith('Error:')),
          reason: '$operation returned an error: ${_text(result)}',
        );
        expect(_text(result), isNot(contains('not implemented')));
        expect(_text(result), isNot(contains('not configured')));
      });
    }
  });

  group('confirm-gating', () {
    for (final operation in disruptiveOperations) {
      test('$operation without confirm is gated', () async {
        final args =
            <String, dynamic>{'operation': operation, ...?happyPath[operation]}
              ..remove('confirm')
              // dry-run-exempt ops (restore-state) still gate a real (non-dry-run)
              // apply, so drop dry_run to exercise the gate.
              ..remove('dry_run');
        final result = await _dispatch(args);
        expect(_text(result), contains('disrupts the live system'));
      });
    }
  });

  group('state backup & restore (end-to-end)', () {
    Future<CallToolResult> dispatchWith(
      Map<String, dynamic> args, {
      String? secret,
    }) => buildTeltonikaRouter(
      client: _server(),
      backupSecret: secret,
    ).dispatch(args);

    test(
      'save-state then restore-state round-trips through the router',
      () async {
        final dir = '${backupDir.path}/e2e_roundtrip';
        final save = await dispatchWith({
          'operation': 'save-state',
          'path': dir,
          'sections': 'system',
          'overwrite': true,
        }, secret: 'pw');
        expect(_text(save), isNot(startsWith('Error:')), reason: _text(save));
        expect(_text(save), contains('"encrypted": true'));

        final dryRun = await dispatchWith({
          'operation': 'restore-state',
          'path': dir,
          'dry_run': true,
        }, secret: 'pw');
        expect(
          _text(dryRun),
          isNot(startsWith('Error:')),
          reason: _text(dryRun),
        );
        expect(_text(dryRun), contains('"dry_run": true'));

        final apply = await dispatchWith({
          'operation': 'restore-state',
          'path': dir,
          'confirm': true,
        }, secret: 'pw');
        expect(_text(apply), isNot(startsWith('Error:')), reason: _text(apply));
        expect(_text(apply), contains('"applied": true'));
      },
    );

    test(
      'restore PUTs the original config payload, not the response envelope',
      () async {
        final dir = '${backupDir.path}/e2e_payload';
        Object? capturedPutBody;
        const payload = [
          {'password': 'plain-secret', 'hostname': 'router'},
        ];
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
          if (path == '/api/v1/system/config') {
            if (request.method == 'PUT') {
              capturedPutBody = jsonDecode(request.body);
              return FakeResponse.json(200, data: {'success': true});
            }
            // GET returns the payload wrapped in a {success, data} envelope.
            return FakeResponse.json(
              200,
              data: {'success': true, 'data': payload},
            );
          }
          return FakeResponse(404, body: 'unexpected ${request.method} $path');
        });
        final cfg = ServerConfig(host: 'r', username: 'u', password: 'p');
        RutosRestClient makeClient() => RutosRestClient(
          config: cfg,
          httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
        );

        final save =
            await buildTeltonikaRouter(
              client: makeClient(),
              backupSecret: 'pw',
            ).dispatch({
              'operation': 'save-state',
              'path': dir,
              'sections': 'system',
              'overwrite': true,
            });
        expect(_text(save), isNot(startsWith('Error:')), reason: _text(save));

        final apply =
            await buildTeltonikaRouter(
              client: makeClient(),
              backupSecret: 'pw',
            ).dispatch({
              'operation': 'restore-state',
              'path': dir,
              'sections': 'system',
              'confirm': true,
            });
        expect(_text(apply), contains('"applied": true'), reason: _text(apply));

        // The round-tripped PUT body is the ORIGINAL payload, not the envelope.
        expect(capturedPutBody, payload);
      },
    );

    test(
      'save-state refuses a secret section without a backup secret',
      () async {
        final dir = '${backupDir.path}/e2e_refuse';
        final result = await dispatchWith({
          'operation': 'save-state',
          'path': dir,
          'sections': 'system',
          'overwrite': true,
        });
        expect(_text(result), startsWith('Error:'));
        expect(_text(result), contains('backup secret'));
        expect(Directory(dir).existsSync(), isFalse);
      },
    );

    test('restore-state without confirm is gated by the handler', () async {
      final dir = '${backupDir.path}/e2e_gate';
      await dispatchWith({
        'operation': 'save-state',
        'path': dir,
        'sections': 'system',
        'overwrite': true,
      }, secret: 'pw');
      final result = await dispatchWith({
        'operation': 'restore-state',
        'path': dir,
      }, secret: 'pw');
      expect(_text(result), startsWith('Error:'));
      expect(_text(result), contains('confirm'));
    });

    test('restore-state with the wrong passphrase fails fast', () async {
      final dir = '${backupDir.path}/e2e_wrongpass';
      await dispatchWith({
        'operation': 'save-state',
        'path': dir,
        'sections': 'system',
        'overwrite': true,
      }, secret: 'right-pass');
      final result = await dispatchWith({
        'operation': 'restore-state',
        'path': dir,
        'confirm': true,
      }, secret: 'wrong-pass');
      expect(_text(result), startsWith('Error:'));
      expect(_text(result), contains('secret is incorrect'));
    });
  });

  group('error paths', () {
    test('set-band requires bands', () async {
      final result = await _dispatch({
        'operation': 'set-band',
        'confirm': true,
      });
      expect(_text(result), contains('required'));
    });

    test('set-operator requires operator_code', () async {
      final result = await _dispatch({
        'operation': 'set-operator',
        'confirm': true,
      });
      expect(_text(result), contains('required'));
    });

    test('set-connection-mode requires a mode', () async {
      final result = await _dispatch({
        'operation': 'set-connection-mode',
        'confirm': true,
      });
      expect(_text(result), contains('required'));
    });

    test('set-wifi requires a radio', () async {
      // set-wifi is confirm-gated; pass confirm so the handler reaches its
      // own required-argument validation.
      final result = await _dispatch({
        'operation': 'set-wifi',
        'confirm': true,
      });
      expect(_text(result), contains('required'));
    });

    test('set-data-limit requires limit_mb', () async {
      final result = await _dispatch({'operation': 'set-data-limit'});
      expect(_text(result), contains('required'));
    });

    test('save-state requires a path', () async {
      final result = await _dispatch({'operation': 'save-state'});
      expect(_text(result), contains('path'));
    });

    test('restore-state requires a path', () async {
      // dry_run:true is exempt from the confirm gate, so it reaches the
      // handler's required-path validation.
      final result = await _dispatch({
        'operation': 'restore-state',
        'dry_run': true,
      });
      expect(_text(result), contains('path'));
    });

    test('an unknown operation is rejected', () async {
      final result = await _dispatch({'operation': 'nope'});
      expect(_text(result), contains('Unknown operation'));
    });
  });

  test('createTeltonikaServer builds the registered tool', () {
    final server = createTeltonikaServer(
      ServerConfig(host: 'h', username: 'u', password: 'p'),
    );
    expect(server, isNotNull);
  });
}
