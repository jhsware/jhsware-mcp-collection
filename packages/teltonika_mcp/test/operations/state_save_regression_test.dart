import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcp_core/mcp_core.dart';
import 'package:teltonika_mcp/src/backup/backup_manifest.dart';
import 'package:teltonika_mcp/src/backup/backup_writer.dart';
import 'package:test/test.dart';

Map<String, dynamic> _fx(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync())
        as Map<String, dynamic>;

/// Compares [actual] to a committed golden, creating it on first run.
void _expectGolden(String name, String actual) {
  final file = File('test/golden/backup/$name');
  if (!file.existsSync()) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(actual);
  }
  expect(
    actual,
    file.readAsStringSync(),
    reason:
        'golden mismatch for $name; '
        'delete test/golden/backup/$name to regenerate.',
  );
}

void main() {
  test('produces a deterministic, in-place-encrypted backup', () async {
    // Fixed salt + nonce + timestamp make the whole backup deterministic.
    final codec = SecretCodec(
      passphrase: 'backup-pass',
      salt: List<int>.filled(16, 7),
      nonceSource: () => Uint8List.fromList(List<int>.filled(12, 9)),
    );
    final dir = Directory.systemTemp.createTempSync('telt_golden_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final result = await BackupWriter(directory: dir, codec: codec).write(
      sections: {
        'wireless': _fx('config_wireless'),
        'system': _fx('config_system'),
      },
      createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
      device: const BackupDevice(
        model: 'TCR100',
        firmware: 'RUTX_R_00.07.06',
        serialRedacted: '****6789',
      ),
      apiVersion: 'v1',
    );
    expect(result, isA<BackupWritten>());

    final wirelessYaml = File('${dir.path}/wireless.yaml').readAsStringSync();
    final systemYaml = File('${dir.path}/system.yaml').readAsStringSync();
    final manifestYaml = File('${dir.path}/manifest.yaml').readAsStringSync();

    // In-place encryption semantics.
    expect(wirelessYaml, contains('ENC[v1:'));
    expect(wirelessYaml, isNot(contains('s3cr3t-home-psk')));
    expect(wirelessYaml, isNot(contains('guestpass123')));
    expect(wirelessYaml, contains('TCR-Home'));
    expect(systemYaml, contains(r'$6$'));
    expect(systemYaml, isNot(contains('ENC[v1:')));

    // Deterministic golden comparison.
    _expectGolden('wireless.yaml', wirelessYaml);
    _expectGolden('system.yaml', systemYaml);
    _expectGolden('manifest.yaml', manifestYaml);

    // Manifest integrity: each recorded sha256 matches the bytes on disk.
    final manifest = BackupManifest.fromYaml(manifestYaml);
    for (final entry in manifest.files) {
      final bytes = File('${dir.path}/${entry.name}').readAsBytesSync();
      expect(entry.sha256, sha256Hex(bytes), reason: entry.name);
    }

    // The verifier is accepted by the same passphrase + recorded salt.
    final encryption = manifest.encryption!;
    final check = SecretCodec(
      passphrase: 'backup-pass',
      salt: base64.decode(encryption.saltBase64),
    );
    expect(check.matchesVerifier(encryption.verifier), isTrue);
  });
}
