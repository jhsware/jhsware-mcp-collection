import 'dart:io';

import 'package:teltonika_mcp/src/backup/backup_reader.dart';
import 'package:test/test.dart';

/// Reuses the committed golden backup written by save-state's regression test
/// (passphrase `backup-pass`) to prove the save -> restore round-trip.
void main() {
  final goldenDir = Directory('test/golden/backup');

  test('decrypts the golden backup with the correct secret', () async {
    final loaded = await BackupReader(
      directory: goldenDir,
      backupSecret: 'backup-pass',
    ).load();
    expect(loaded, isA<RestoreLoaded>());
    final result = loaded as RestoreLoaded;

    final wireless = result.sections.firstWhere((s) => s.name == 'wireless');
    expect(wireless.decryptedFieldCount, 2);
    final radios = ((wireless.data as Map)['data'] as List).cast<Map>();
    expect(radios[0]['wpa_psk'], 's3cr3t-home-psk');
    expect(radios[0]['ssid'], 'TCR-Home');
    expect(radios[1]['key'], 'guestpass123');

    // The already-hashed admin password is restored verbatim, not decrypted.
    final system = result.sections.firstWhere((s) => s.name == 'system');
    expect(system.decryptedFieldCount, 0);
    final admin = ((system.data as Map)['data'] as List).cast<Map>()[1];
    expect('${admin['password']}', startsWith(r'$6$'));
  });

  test('rejects the wrong secret', () async {
    final loaded = await BackupReader(
      directory: goldenDir,
      backupSecret: 'not-the-pass',
    ).load();
    expect(loaded, isA<RestoreError>());
    expect((loaded as RestoreError).message, contains('secret is incorrect'));
  });

  test('rejects a missing secret on an encrypted backup', () async {
    final loaded = await BackupReader(directory: goldenDir).load();
    expect(loaded, isA<RestoreError>());
    expect((loaded as RestoreError).message, contains('no backup secret'));
  });
}
