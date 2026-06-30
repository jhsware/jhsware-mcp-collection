import 'package:mcp_core/mcp_core.dart';
import 'package:teltonika_mcp/src/backup/backup_manifest.dart';
import 'package:test/test.dart';

BackupManifest _sample() => BackupManifest(
  schemaVersion: 1,
  createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
  device: BackupDevice(
    model: 'TCR100',
    firmware: 'RUTX_R_00.07.0',
    serialRedacted: BackupManifest.redactSerial('SN0123456789'),
  ),
  apiVersion: 'v1',
  encryption: const BackupEncryption(
    iterations: 200000,
    saltBase64: 'c2FsdHNhbHQ=',
    verifier: 'ENC[v1:AAAA]',
  ),
  files: [
    BackupFileEntry(
      name: 'system.yaml',
      section: 'system',
      sha256: sha256Hex(const [1, 2, 3]),
      encryptedFieldCount: 0,
    ),
    BackupFileEntry(
      name: 'wireless.yaml',
      section: 'wireless',
      sha256: sha256Hex(const [4, 5, 6]),
      encryptedFieldCount: 2,
    ),
  ],
);

void main() {
  group('BackupManifest', () {
    test('round-trips through YAML', () {
      final original = _sample();
      final restored = BackupManifest.fromYaml(original.toYaml());
      expect(restored.toYamlMap(), original.toYamlMap());
    });

    test('rejects YAML that is not a mapping', () {
      expect(
        () => BackupManifest.fromYaml('- just\n- a\n- list\n'),
        throwsFormatException,
      );
    });

    test('redacts the serial — the raw serial never appears', () {
      final manifest = _sample();
      final yaml = manifest.toYaml();
      expect(yaml, isNot(contains('SN0123456789')));
      expect(yaml, isNot(contains('0123456789')));
      expect(manifest.device.serialRedacted, endsWith('6789'));
      expect(manifest.device.serialRedacted, startsWith('*'));
    });

    test('per-file sha256 matches sha256Hex and is 64 hex chars', () {
      final entry = _sample().files.first;
      expect(entry.sha256, sha256Hex(const [1, 2, 3]));
      expect(entry.sha256, hasLength(64));
    });

    test('omits encryption when there is nothing to encrypt', () {
      final manifest = BackupManifest(
        createdAt: DateTime.utc(2026),
        device: const BackupDevice(model: 'TCR100'),
        files: const [],
      );
      expect(manifest.toYamlMap().containsKey('encryption'), isFalse);
      final restored = BackupManifest.fromYaml(manifest.toYaml());
      expect(restored.encryption, isNull);
      expect(restored.files, isEmpty);
    });
  });

  group('redactSerial', () {
    test('keeps only the last four characters', () {
      expect(BackupManifest.redactSerial('SN0123456789'), '********6789');
    });

    test('fully masks short serials', () {
      expect(BackupManifest.redactSerial('ABCD'), '****');
      expect(BackupManifest.redactSerial('AB'), '**');
    });
  });
}
