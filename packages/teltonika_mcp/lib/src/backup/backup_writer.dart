import 'dart:convert';
import 'dart:io';

import 'package:mcp_core/mcp_core.dart';

import 'backup_manifest.dart';
import 'sensitive_fields.dart';

/// The outcome of a [BackupWriter.write] call.
sealed class BackupResult {
  const BackupResult();
}

/// The backup was written successfully.
class BackupWritten extends BackupResult {
  /// Creates a [BackupWritten] result.
  const BackupWritten({
    required this.directory,
    required this.manifest,
    this.label,
  });

  /// The directory the backup was written into.
  final String directory;

  /// The manifest that was written (and describes every section file).
  final BackupManifest manifest;

  /// The optional human label recorded for the backup.
  final String? label;
}

/// The configuration contained secret plaintext but no [SecretCodec] was
/// available, so — per the refuse-without-secret policy — nothing was written.
class BackupNeedsSecret extends BackupResult {
  /// Creates a [BackupNeedsSecret] result listing the offending [sections].
  const BackupNeedsSecret(this.sections);

  /// The sections that contained at least one secret needing encryption.
  final List<String> sections;
}

/// Orchestrates a multi-file, per-field-encrypted YAML backup.
///
/// For each section it encrypts sensitive, non-hashed leaf values in place via
/// the optional [SecretCodec] (already-hashed and non-secret values are left
/// verbatim), writes one `<section>.yaml` plus a `manifest.yaml`, and returns a
/// [BackupResult]. If any section needs encryption and no codec is supplied it
/// writes nothing and returns [BackupNeedsSecret].
class BackupWriter {
  /// Creates a writer targeting [directory], optionally encrypting with [codec].
  BackupWriter({required this.directory, SecretCodec? codec}) : _codec = codec;

  /// The target directory (created on [write] if absent).
  final Directory directory;

  final SecretCodec? _codec;

  /// Transforms and writes [sections] (insertion-ordered `name -> rawConfig`)
  /// plus a `manifest.yaml`, stamped with [createdAt] and the redacted
  /// [device] / [apiVersion] / [label].
  Future<BackupResult> write({
    required Map<String, Object?> sections,
    required DateTime createdAt,
    BackupDevice device = const BackupDevice(),
    String? apiVersion,
    String? label,
  }) async {
    // 1. Transform every section in memory first, so the refuse-without-secret
    //    rule can write nothing when a secret is required but unavailable.
    final transformed = <String, ({Object? data, int encrypted})>{};
    final needSecret = <String>[];
    for (final entry in sections.entries) {
      final result = _encryptInPlace(entry.value, const []);
      if (result.needsSecret) needSecret.add(entry.key);
      transformed[entry.key] = (data: result.data, encrypted: result.encrypted);
    }
    if (needSecret.isNotEmpty && _codec == null) {
      return BackupNeedsSecret(needSecret);
    }

    // 2. Render YAML + per-file checksums.
    final rendered = <String, String>{};
    final files = <BackupFileEntry>[];
    for (final entry in transformed.entries) {
      final fileName = '${entry.key}.yaml';
      final yaml = writeYaml(entry.value.data);
      rendered[fileName] = yaml;
      files.add(
        BackupFileEntry(
          name: fileName,
          section: entry.key,
          sha256: sha256Hex(utf8.encode(yaml)),
          encryptedFieldCount: entry.value.encrypted,
        ),
      );
    }

    // 3. Build the manifest (no key material — only salt + verifier).
    final codec = _codec;
    final manifest = BackupManifest(
      createdAt: createdAt.toUtc(),
      device: device,
      apiVersion: apiVersion,
      encryption: codec == null
          ? null
          : BackupEncryption(
              iterations: SecretCodec.pbkdf2Iterations,
              saltBase64: base64.encode(codec.salt),
              verifier: codec.verifier(),
            ),
      files: files,
    );

    // 4. Write to disk.
    await directory.create(recursive: true);
    for (final entry in rendered.entries) {
      await File('${directory.path}/${entry.key}').writeAsString(entry.value);
    }
    await File(
      '${directory.path}/manifest.yaml',
    ).writeAsString(manifest.toYaml());

    return BackupWritten(
      directory: directory.path,
      manifest: manifest,
      label: label,
    );
  }

  /// Recursively copies [node], replacing each leaf classified
  /// [LeafClassification.encrypt] with an `ENC[...]` token. Returns the
  /// transformed tree, the number of encrypted leaves, and whether a secret was
  /// required but unavailable (when no codec is configured).
  ({Object? data, int encrypted, bool needsSecret}) _encryptInPlace(
    Object? node,
    List<String> path,
  ) {
    if (node is Map) {
      final out = <String, dynamic>{};
      var encrypted = 0;
      var needsSecret = false;
      node.forEach((key, value) {
        final r = _encryptInPlace(value, [...path, '$key']);
        out['$key'] = r.data;
        encrypted += r.encrypted;
        needsSecret = needsSecret || r.needsSecret;
      });
      return (data: out, encrypted: encrypted, needsSecret: needsSecret);
    }
    if (node is List) {
      final out = <dynamic>[];
      var encrypted = 0;
      var needsSecret = false;
      for (final value in node) {
        // List elements keep the enclosing key as their path, so e.g. a
        // `keys: [..]` list classifies each element under `keys`.
        final r = _encryptInPlace(value, path);
        out.add(r.data);
        encrypted += r.encrypted;
        needsSecret = needsSecret || r.needsSecret;
      }
      return (data: out, encrypted: encrypted, needsSecret: needsSecret);
    }
    if (classifyLeaf(path, node) == LeafClassification.encrypt) {
      final codec = _codec;
      if (codec == null) {
        return (data: node, encrypted: 0, needsSecret: true);
      }
      final plaintext = node is String ? node : '$node';
      return (data: codec.encrypt(plaintext), encrypted: 1, needsSecret: false);
    }
    return (data: node, encrypted: 0, needsSecret: false);
  }
}
