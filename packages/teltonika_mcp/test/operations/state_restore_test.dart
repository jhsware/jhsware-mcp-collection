import 'dart:convert';
import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:teltonika_mcp/src/backup/backup_writer.dart';
import 'package:teltonika_mcp/src/operations/state.dart';
import 'package:teltonika_mcp/src/rutos/rest_client.dart';
import 'package:test/test.dart';

String _text(CallToolResult r) => (r.content.first as TextContent).text;

Map<String, dynamic> _fx(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync())
        as Map<String, dynamic>;

/// Records the PUT calls a restore makes against the fake device.
class _Recorder {
  final List<String> puts = [];
  final Map<String, String> bodies = {};
}

RutosRestClient _client(_Recorder rec) {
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
    if (request.method == 'PUT') {
      rec.puts.add(path);
      rec.bodies[path] = request.body;
      return FakeResponse.json(200, data: {'success': true});
    }
    return FakeResponse(404, body: 'no $path');
  });
  final cfg = ServerConfig(host: 'r', username: 'u', password: 'p');
  return RutosRestClient(
    config: cfg,
    httpClient: JsonHttpClient(baseUrl: cfg.baseUrl, httpClient: fake),
  );
}

Future<Directory> _writeBackup({String? secret}) async {
  final dir = Directory.systemTemp.createTempSync('telt_restore_src_');
  final codec = secret == null ? null : SecretCodec.generate(secret);
  await BackupWriter(directory: dir, codec: codec).write(
    sections: {
      'wireless': _fx('config_wireless'),
      'system': _fx('config_system'),
      'mobile': _fx('config_mobile'),
    },
    createdAt: DateTime.utc(2026, 1, 1),
    apiVersion: 'v1',
  );
  return dir;
}

Operation _restoreOp(_Recorder rec, {String? backupSecret}) => stateOperations(
  _client(rec),
  backupSecret: backupSecret,
).firstWhere((o) => o.name == 'restore-state');

void main() {
  late _Recorder rec;
  late Directory backup;
  setUp(() async {
    rec = _Recorder();
    backup = await _writeBackup(secret: 'pw');
  });
  tearDown(() {
    if (backup.existsSync()) backup.deleteSync(recursive: true);
  });

  test('dry_run previews the plan without any device writes', () async {
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({'path': backup.path, 'dry_run': true});
    final text = _text(result);
    expect(text, isNot(startsWith('Error:')), reason: text);
    expect(rec.puts, isEmpty);

    final json = jsonDecode(text) as Map<String, dynamic>;
    expect(json['dry_run'], isTrue);
    expect(json['total_sections'], 3);
    final order = [
      for (final s in json['would_apply'] as List) (s as Map)['section'],
    ];
    // Safe restore order: system (10) < wireless (80) < mobile (100).
    expect(order, ['system', 'wireless', 'mobile']);
  });

  test('refuses to apply without confirm (no writes)', () async {
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({'path': backup.path});
    expect(_text(result), startsWith('Error:'));
    expect(_text(result), contains('confirm'));
    expect(rec.puts, isEmpty);
  });

  test('applies sections in restore order with decrypted values', () async {
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({'path': backup.path, 'confirm': true});
    final text = _text(result);
    expect(text, isNot(startsWith('Error:')), reason: text);

    expect(rec.puts, [
      '/api/v1/system/config',
      '/api/v1/wireless/config',
      '/api/v1/mobile/config',
    ]);
    final wirelessBody = rec.bodies['/api/v1/wireless/config']!;
    expect(wirelessBody, contains('s3cr3t-home-psk'));
    expect(wirelessBody, isNot(contains('ENC[v1:')));

    final json = jsonDecode(text) as Map<String, dynamic>;
    expect(json['applied'], isTrue);
    expect(json['failures'], 0);
  });

  test('a wrong passphrase fails fast with no writes', () async {
    final op = _restoreOp(rec, backupSecret: 'wrong');
    final result = await op.handler({'path': backup.path, 'confirm': true});
    expect(_text(result), startsWith('Error:'));
    expect(_text(result), contains('secret is incorrect'));
    expect(rec.puts, isEmpty);
  });

  test('a missing passphrase on an encrypted backup fails fast', () async {
    final op = _restoreOp(rec); // no secret
    final result = await op.handler({'path': backup.path, 'confirm': true});
    expect(_text(result), startsWith('Error:'));
    expect(_text(result), contains('no backup secret'));
    expect(rec.puts, isEmpty);
  });

  test('a checksum mismatch aborts before any write', () async {
    final wireless = File('${backup.path}/wireless.yaml');
    wireless.writeAsStringSync('${wireless.readAsStringSync()}\n# tampered\n');
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({'path': backup.path, 'confirm': true});
    expect(_text(result), startsWith('Error:'));
    expect(_text(result), contains('Integrity check failed'));
    expect(rec.puts, isEmpty);
  });

  test('honours a sections subset', () async {
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({
      'path': backup.path,
      'confirm': true,
      'sections': 'wireless',
    });
    expect(_text(result), isNot(startsWith('Error:')), reason: _text(result));
    expect(rec.puts, ['/api/v1/wireless/config']);
  });

  test('reports a corrupt manifest', () async {
    final dir = Directory.systemTemp.createTempSync('telt_corrupt_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    File('${dir.path}/manifest.yaml').writeAsStringSync('- not\n- a\n- map\n');
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({'path': dir.path, 'confirm': true});
    expect(_text(result), startsWith('Error:'));
    expect(rec.puts, isEmpty);
  });

  test('reports an unsupported schema version', () async {
    final dir = Directory.systemTemp.createTempSync('telt_oldschema_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    File(
      '${dir.path}/manifest.yaml',
    ).writeAsStringSync('schema_version: 99\nfiles: []\n');
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({'path': dir.path});
    expect(_text(result), contains('schema_version'));
    expect(rec.puts, isEmpty);
  });

  test('reports a missing backup directory', () async {
    final op = _restoreOp(rec, backupSecret: 'pw');
    final result = await op.handler({'path': '${backup.path}/nope'});
    expect(_text(result), startsWith('Error:'));
    expect(_text(result), contains('does not exist'));
  });

  test('reports a missing connection when unconfigured', () async {
    final op = stateOperations(
      null,
      backupSecret: 'pw',
    ).firstWhere((o) => o.name == 'restore-state');
    final result = await op.handler({'path': backup.path, 'dry_run': true});
    expect(_text(result), contains('not configured'));
  });

  test(
    'with backup-root set, rejects a path outside the root (no writes)',
    () async {
      final root = Directory.systemTemp.createTempSync('telt_restore_root_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final op = stateOperations(
        _client(rec),
        backupSecret: 'pw',
        backupRoot: root.path,
      ).firstWhere((o) => o.name == 'restore-state');
      // `backup` is a temp dir created outside `root`.
      final result = await op.handler({'path': backup.path, 'confirm': true});
      expect(_text(result), startsWith('Error:'));
      expect(_text(result), contains('backup root'));
      expect(rec.puts, isEmpty);
    },
  );
}
