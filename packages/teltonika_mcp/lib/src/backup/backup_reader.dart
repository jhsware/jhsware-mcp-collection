import 'dart:convert';
import 'dart:io';

import 'package:mcp_core/mcp_core.dart';

import 'backup_manifest.dart';

/// The schema version this build can read.
const int supportedBackupSchemaVersion = 1;

/// One section loaded (and decrypted) from a backup, ready to apply.
class RestoreSection {
  /// Creates a [RestoreSection].
  const RestoreSection({
    required this.name,
    required this.data,
    required this.decryptedFieldCount,
  });

  /// The config-section name.
  final String name;

  /// The decrypted, plain config tree (`ENC[...]` tokens resolved).
  final Object? data;

  /// How many leaf values were decrypted in this section.
  final int decryptedFieldCount;
}

/// The outcome of [BackupReader.load].
sealed class RestoreLoad {
  const RestoreLoad();
}

/// The backup loaded, verified and decrypted successfully.
class RestoreLoaded extends RestoreLoad {
  /// Creates a [RestoreLoaded] result.
  const RestoreLoaded({
    required this.manifest,
    required this.sections,
    this.warnings = const [],
  });

  /// The parsed manifest.
  final BackupManifest manifest;

  /// The decrypted sections, in manifest order.
  final List<RestoreSection> sections;

  /// Non-fatal warnings gathered while loading.
  final List<String> warnings;
}

/// The backup could not be loaded/verified; nothing should be applied.
class RestoreError extends RestoreLoad {
  /// Creates a [RestoreError] with a secret-free [message] and [suggestion].
  const RestoreError(this.message, {this.suggestion});

  /// A human-readable, secret-free description of the problem.
  final String message;

  /// An optional suggestion for how to proceed.
  final String? suggestion;
}

/// Loads, verifies and decrypts a backup folder created by `save-state`.
///
/// Performs NO device writes. Validates the manifest schema, checks the
/// passphrase against the stored verifier, verifies each file's SHA-256, and
/// decrypts `ENC[...]` leaves in place. Any problem yields a [RestoreError]
/// before a single value would be applied.
class BackupReader {
  /// Creates a reader for [directory], decrypting with [backupSecret] if set.
  BackupReader({required this.directory, String? backupSecret})
    : _secret = backupSecret;

  /// The backup directory to read.
  final Directory directory;

  final String? _secret;

  /// Loads and verifies the backup, optionally limited to [onlySections].
  Future<RestoreLoad> load({List<String>? onlySections}) async {
    final manifestFile = File('${directory.path}/manifest.yaml');
    if (!await manifestFile.exists()) {
      return const RestoreError(
        'No manifest.yaml was found in the backup directory.',
        suggestion: 'Point path at a folder created by save-state.',
      );
    }

    final BackupManifest manifest;
    try {
      manifest = BackupManifest.fromYaml(await manifestFile.readAsString());
    } catch (_) {
      return const RestoreError(
        'The backup manifest.yaml is missing required fields or is corrupt.',
        suggestion: 'Re-create the backup with save-state.',
      );
    }

    if (manifest.schemaVersion != supportedBackupSchemaVersion) {
      return RestoreError(
        'Unsupported backup schema_version ${manifest.schemaVersion} '
        '(this build supports $supportedBackupSchemaVersion).',
        suggestion:
            'Restore this backup with a matching teltonika_mcp version.',
      );
    }

    // Build (and verify) the decryption key only when the backup is encrypted.
    SecretCodec? codec;
    final encryption = manifest.encryption;
    if (encryption != null) {
      if (_secret == null || _secret.isEmpty) {
        return const RestoreError(
          'This backup contains encrypted values but no backup secret was '
          'provided.',
          suggestion:
              'Set --backup-secret / TELTONIKA_BACKUP_SECRET to the passphrase '
              'used when the backup was created.',
        );
      }
      List<int> salt;
      try {
        salt = base64.decode(encryption.saltBase64);
      } catch (_) {
        return const RestoreError(
          'The backup manifest has an invalid encryption salt.',
          suggestion: 'The manifest may be corrupt; re-create the backup.',
        );
      }
      try {
        codec = SecretCodec(passphrase: _secret, salt: salt);
      } on SecretCodecException catch (failure) {
        return RestoreError(
          'Could not initialise decryption: '
          '${failure.message}.',
        );
      }
      if (!codec.matchesVerifier(encryption.verifier)) {
        return const RestoreError(
          'The backup secret is incorrect for this backup.',
          suggestion:
              'Provide the same passphrase that was used to create the backup.',
        );
      }
    }

    final sections = <RestoreSection>[];
    for (final entry in manifest.files) {
      if (onlySections != null && !onlySections.contains(entry.section)) {
        continue;
      }
      final file = File('${directory.path}/${entry.name}');
      if (!await file.exists()) {
        return RestoreError(
          'Backup file "${entry.name}" listed in the manifest is missing.',
          suggestion: 'The backup folder is incomplete.',
        );
      }
      final bytes = await file.readAsBytes();
      if (sha256Hex(bytes) != entry.sha256) {
        return RestoreError(
          'Integrity check failed for "${entry.name}" (checksum mismatch).',
          suggestion:
              'The file was modified or is corrupt; restore aborted before any '
              'device write.',
        );
      }
      try {
        final parsed = readYaml(utf8.decode(bytes));
        final decrypted = _decryptInPlace(parsed, codec);
        sections.add(
          RestoreSection(
            name: entry.section,
            data: decrypted.data,
            decryptedFieldCount: decrypted.count,
          ),
        );
      } on SecretCodecException catch (failure) {
        return RestoreError(
          'Failed to decrypt "${entry.name}": ${failure.message}.',
          suggestion: 'The backup secret may be wrong or the file corrupt.',
        );
      }
    }

    if (sections.isEmpty) {
      return const RestoreError(
        'The backup contains no matching sections to restore.',
        suggestion: 'Check the sections filter against the backup contents.',
      );
    }

    return RestoreLoaded(manifest: manifest, sections: sections);
  }

  ({Object? data, int count}) _decryptInPlace(
    Object? node,
    SecretCodec? codec,
  ) {
    if (node is Map) {
      final out = <String, dynamic>{};
      var count = 0;
      node.forEach((key, value) {
        final r = _decryptInPlace(value, codec);
        out['$key'] = r.data;
        count += r.count;
      });
      return (data: out, count: count);
    }
    if (node is List) {
      final out = <dynamic>[];
      var count = 0;
      for (final value in node) {
        final r = _decryptInPlace(value, codec);
        out.add(r.data);
        count += r.count;
      }
      return (data: out, count: count);
    }
    if (node is String && SecretCodec.isEncryptedToken(node)) {
      if (codec == null) {
        throw const SecretCodecException(
          'encountered an encrypted value but no key is available',
        );
      }
      return (data: codec.decrypt(node), count: 1);
    }
    return (data: node, count: 0);
  }
}
