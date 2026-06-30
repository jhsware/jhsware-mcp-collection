import 'package:mcp_core/mcp_core.dart';

/// One entry in [BackupManifest.files]: a single backed-up section file.
class BackupFileEntry {
  /// Creates a [BackupFileEntry].
  const BackupFileEntry({
    required this.name,
    required this.section,
    required this.sha256,
    required this.encryptedFieldCount,
  });

  /// Builds an entry from a parsed YAML map.
  factory BackupFileEntry.fromMap(Map<String, dynamic> map) => BackupFileEntry(
    name: '${map['name']}',
    section: '${map['section']}',
    sha256: '${map['sha256']}',
    encryptedFieldCount: (map['encrypted_field_count'] as num?)?.toInt() ?? 0,
  );

  /// The backup file name (`<section>.yaml`).
  final String name;

  /// The config-section name this file holds.
  final String section;

  /// Lowercase hex SHA-256 of the file's bytes (see `sha256Hex`).
  final String sha256;

  /// How many leaf values in the file were encrypted in place.
  final int encryptedFieldCount;

  /// The canonical map form for YAML serialisation.
  Map<String, dynamic> toMap() => {
    'name': name,
    'section': section,
    'sha256': sha256,
    'encrypted_field_count': encryptedFieldCount,
  };
}

/// Device identity recorded in a backup. Identifiers are stored redacted.
class BackupDevice {
  /// Creates a [BackupDevice].
  const BackupDevice({this.model, this.firmware, this.serialRedacted});

  /// Builds a device from a parsed YAML map.
  factory BackupDevice.fromMap(Map<String, dynamic> map) => BackupDevice(
    model: map['model'] as String?,
    firmware: map['firmware'] as String?,
    serialRedacted: map['serial'] as String?,
  );

  /// The device model (e.g. `TCR100`).
  final String? model;

  /// The firmware version string.
  final String? firmware;

  /// The device serial, already redacted (never the raw serial).
  final String? serialRedacted;

  /// The canonical map form for YAML serialisation.
  Map<String, dynamic> toMap() => {
    if (model != null) 'model': model,
    if (firmware != null) 'firmware': firmware,
    if (serialRedacted != null) 'serial': serialRedacted,
  };
}

/// Encryption parameters recorded in a backup. Holds no key material — only the
/// public KDF salt and a verifier token used to pre-check the passphrase.
class BackupEncryption {
  /// Creates a [BackupEncryption].
  const BackupEncryption({
    this.mode = 'per-field',
    this.kdf = 'PBKDF2-HMAC-SHA256',
    required this.iterations,
    required this.saltBase64,
    required this.verifier,
  });

  /// Builds encryption metadata from a parsed YAML map.
  factory BackupEncryption.fromMap(Map<String, dynamic> map) =>
      BackupEncryption(
        mode: '${map['mode'] ?? 'per-field'}',
        kdf: '${map['kdf'] ?? 'PBKDF2-HMAC-SHA256'}',
        iterations: (map['iterations'] as num?)?.toInt() ?? 0,
        saltBase64: '${map['salt']}',
        verifier: '${map['verifier']}',
      );

  /// The encryption layout; always `per-field` for this backup format.
  final String mode;

  /// The key-derivation function identifier.
  final String kdf;

  /// The KDF iteration count.
  final int iterations;

  /// Base64 of the KDF salt (public, not secret).
  final String saltBase64;

  /// A `SecretCodec` verifier token over the known marker (public, not secret).
  final String verifier;

  /// The canonical map form for YAML serialisation.
  Map<String, dynamic> toMap() => {
    'mode': mode,
    'kdf': kdf,
    'iterations': iterations,
    'salt': saltBase64,
    'verifier': verifier,
  };
}

/// Metadata for a multi-file, per-field-encrypted YAML state backup.
///
/// Serialises to/from canonical YAML via `mcp_core`'s `writeYaml`/`readYaml`.
/// Contains no plaintext secret and no unredacted device identifier.
class BackupManifest {
  /// Creates a [BackupManifest].
  BackupManifest({
    this.schemaVersion = 1,
    required this.createdAt,
    required this.device,
    this.apiVersion,
    this.encryption,
    required this.files,
  });

  /// Builds a manifest from a parsed YAML map.
  factory BackupManifest.fromMap(Map<String, dynamic> map) {
    final files = <BackupFileEntry>[];
    final filesRaw = map['files'];
    if (filesRaw is List) {
      for (final item in filesRaw) {
        if (item is Map) {
          files.add(BackupFileEntry.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }
    final device = map['device'];
    final encryption = map['encryption'];
    return BackupManifest(
      schemaVersion: (map['schema_version'] as num?)?.toInt() ?? 1,
      createdAt:
          DateTime.tryParse('${map['created_at']}')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      device: device is Map
          ? BackupDevice.fromMap(Map<String, dynamic>.from(device))
          : const BackupDevice(),
      apiVersion: map['api_version'] as String?,
      encryption: encryption is Map
          ? BackupEncryption.fromMap(Map<String, dynamic>.from(encryption))
          : null,
      files: files,
    );
  }

  /// Parses a manifest from YAML [text] via `readYaml`.
  factory BackupManifest.fromYaml(String text) {
    final parsed = readYaml(text);
    if (parsed is! Map) {
      throw const FormatException('manifest is not a YAML mapping');
    }
    return BackupManifest.fromMap(Map<String, dynamic>.from(parsed));
  }

  /// The manifest schema version.
  final int schemaVersion;

  /// When the backup was taken (UTC).
  final DateTime createdAt;

  /// Redacted device identity.
  final BackupDevice device;

  /// The RutOS API version the backup was read with.
  final String? apiVersion;

  /// Encryption metadata; null only when the backup encrypted nothing.
  final BackupEncryption? encryption;

  /// One entry per backed-up section file.
  final List<BackupFileEntry> files;

  /// The canonical map form (stable key set) for YAML serialisation.
  Map<String, dynamic> toYamlMap() => {
    'schema_version': schemaVersion,
    'created_at': createdAt.toUtc().toIso8601String(),
    'device': device.toMap(),
    if (apiVersion != null) 'api_version': apiVersion,
    if (encryption != null) 'encryption': encryption!.toMap(),
    'files': [for (final entry in files) entry.toMap()],
  };

  /// Serialises this manifest to canonical YAML via `writeYaml`.
  String toYaml() => writeYaml(toYamlMap());

  /// Redacts a device [serial], keeping only the last four characters.
  ///
  /// A serial of four characters or fewer is fully masked.
  static String redactSerial(String serial) {
    final trimmed = serial.trim();
    if (trimmed.length <= 4) return '*' * trimmed.length;
    final visible = trimmed.substring(trimmed.length - 4);
    return '${'*' * (trimmed.length - 4)}$visible';
  }
}
