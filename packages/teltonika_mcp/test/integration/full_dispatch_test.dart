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
      case '/api/v1/modems/config':
        return request.method == 'PUT' ? ok : list(modemConfig);
      case '/api/v1/modems/network/operators':
        return FakeResponse.json(200, data: {'data': operators});
      case '/api/v1/interfaces/config':
        return list(interfaceConfig);
      case '/api/v1/interfaces/config/mobile':
        return ok;
      case '/api/v1/wireless/status':
        return FakeResponse.json(200, data: {'data': wireless});
      case '/api/v1/wireless/config':
        return ok;
      case '/api/v1/mobile/usage':
        return list(dataUsage);
      case '/api/v1/mobile/data-limit':
        return ok;
      case '/api/v1/internet/status':
        return list(failover);
      case '/api/v1/ping_reboot/config':
        return ok;
      case '/api/v1/system/actions/reboot':
        return ok;
      case '/api/v1/system/device/status':
        return list(device);
      case '/api/v1/system/fota/device/status':
        return list(firmware);
      case '/api/v1/diagnostics/ping':
        return list(ping);
      case '/api/v1/system/logs':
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
/// `save-state` needs a writable target directory, so its entry is added at
/// runtime in [main] (see `happyPath`).
const Map<String, Map<String, dynamic>> _baseHappyPath = {
  'signal-status': {},
  'signal-sample': {'samples': 1, 'interval_ms': 0},
  'serving-cell': {},
  'band-status': {},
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
  'set-wifi': {'radio': '2g', 'enabled': true},
  'data-usage': {},
  'set-data-limit': {'limit_mb': 1000},
  'failover-status': {},
  'set-ping-reboot': {'host': '8.8.8.8'},
  'reboot': {'confirm': true},
  'device-status': {},
  'firmware-status': {},
  'ping': {},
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

  // An unencrypted backup that the restore-state dry-run can read. The mock's
  // backed-up sections (wireless/ping_reboot config) hold no secrets, so no
  // backup secret is needed.
  setUpAll(() async {
    await _dispatch({
      'operation': 'save-state',
      'path': '${backupDir.path}/restore_src',
      'overwrite': true,
    });
  });

  // The full happy-path map, including the filesystem-backed state operations.
  final happyPath = <String, Map<String, dynamic>>{
    ..._baseHappyPath,
    'save-state': {'path': '${backupDir.path}/save_out', 'overwrite': true},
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
        final args = <String, dynamic>{
          'operation': operation,
          ...?happyPath[operation],
        }..remove('confirm');
        final result = await _dispatch(args);
        expect(_text(result), contains('disrupts the live system'));
      });
    }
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
      final result = await _dispatch({'operation': 'set-wifi'});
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
