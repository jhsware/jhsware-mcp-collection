import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../backup/backup_manifest.dart';
import '../backup/backup_reader.dart';
import '../backup/backup_writer.dart';
import '../backup/config_sections.dart';
import '../model/parsing.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

/// The state backup/restore operation group on the `teltonika` tool.
///
/// Exposes `save-state` and `restore-state`. [backupSecret] is the passphrase
/// used to encrypt (save) and decrypt (restore) sensitive values; when null
/// (no `--backup-secret`) save-state refuses a configuration that contains
/// secret plaintext and restore-state cannot read an encrypted backup.
List<Operation> stateOperations(
  RutosRestClient? client, {
  String? backupSecret,
  String? backupRoot,
}) {
  // `path` and `sections` are shared by save-state and restore-state; the same
  // JsonSchema instances are reused so the router's schema-collision check sees
  // identical fragments (per mcp_core's collision rules).
  final pathParam = JsonSchema.string(
    description:
        'Target directory on the MCP host: where save-state writes the '
        'backup (created if absent) and where restore-state reads it. '
        'Required.',
  );
  final sectionsParam = JsonSchema.string(
    description:
        'Optional comma-separated subset of config sections (default: '
        'all catalogued sections). Applies to save-state and '
        'restore-state.',
  );
  return <Operation>[
    Operation(
      name: 'save-state',
      description:
          'Back up the full device configuration into a folder of '
          'human-readable YAML files (one per section), encrypting sensitive '
          'values in place. Reads only — it does not change the device.',
      schema: {
        'path': pathParam,
        'sections': sectionsParam,
        'overwrite': JsonSchema.boolean(
          description:
              'Allow save-state to write into a non-empty directory. '
              'Default: false.',
        ),
        'label': JsonSchema.string(
          description: 'Optional human label stored in the backup manifest.',
        ),
      },
      handler: withClient(
        client,
        (c, args) => _saveState(
          c,
          args,
          backupSecret: backupSecret,
          backupRoot: backupRoot,
        ),
      ),
    ),
    Operation(
      name: 'restore-state',
      description:
          'Restore a backup folder (created by save-state) to the device: '
          'verifies integrity, decrypts secrets, and applies the config in a '
          'safe order. Use dry_run:true to preview without changes; the real '
          'apply requires confirm:true and overwrites live config (may drop '
          'the connection).',
      // Disruptive, but dry-run-exempt: a dry_run:true preview is allowed
      // without confirm; a real apply is gated by the router on confirm:true.
      disruptive: true,
      dryRunExempt: true,
      schema: {
        'path': pathParam,
        'sections': sectionsParam,
        'dry_run': JsonSchema.boolean(
          description:
              'Preview the restore plan (sections, decrypted-field counts, '
              'warnings) without touching the device. Default: false.',
        ),
      },
      handler: withClient(
        client,
        (c, args) => _restoreState(
          c,
          args,
          backupSecret: backupSecret,
          backupRoot: backupRoot,
        ),
      ),
    ),
  ];
}

Future<CallToolResult> _saveState(
  RutosRestClient client,
  Map<String, dynamic> args, {
  String? backupSecret,
  String? backupRoot,
}) async {
  final rawPath = (args['path'] as String?)?.trim();
  if (rawPath == null || rawPath.isEmpty) {
    return actionableError(
      'save-state requires a target "path".',
      suggestion:
          'Provide a directory path on the MCP host to write the backup into.',
    );
  }
  final pathError = validateBackupPath(rawPath);
  if (pathError != null) {
    return actionableError(
      'Invalid path: $pathError.',
      suggestion:
          'Use a plain absolute or relative directory path without ".." '
          'segments.',
    );
  }
  final rootError = validateBackupRoot(rawPath, backupRoot);
  if (rootError != null) {
    return actionableError(
      rootError,
      suggestion: 'Choose a path inside the configured backup root.',
    );
  }

  final catalogue = configSections;
  final requested = parseSectionList(args['sections']);
  final selected = <ConfigSection>[];
  if (requested.isEmpty) {
    selected.addAll(catalogue);
  } else {
    for (final name in requested) {
      final section = configSectionByName(name);
      if (section == null) {
        return actionableError(
          'Unknown section "$name".',
          suggestion:
              'Valid sections: ${catalogue.map((s) => s.name).join(", ")}.',
        );
      }
      selected.add(section);
    }
  }

  final overwrite = args['overwrite'] == true;
  final label = (args['label'] as String?)?.trim();
  final directory = Directory(rawPath);

  if (await directory.exists()) {
    final entries = await directory.list().toList();
    if (entries.isNotEmpty && !overwrite) {
      return actionableError(
        'The target directory "$rawPath" is not empty.',
        suggestion:
            'Pass overwrite: true to write the backup into a non-empty '
            'directory.',
      );
    }
  }

  // Fetch each selected section; tolerate (verify) endpoints that 404.
  final sectionData = <String, Object?>{};
  final skipped = <String>[];
  for (final section in selected) {
    try {
      // Store only the config payload (strip any {success, data} envelope) and
      // read from the catalogue endpoint, not a name-derived path.
      sectionData[section.name] = unwrapConfigPayload(
        await client.getConfig(section.endpoint),
      );
    } on HttpFailure {
      skipped.add(section.name);
    }
  }
  if (sectionData.isEmpty) {
    return actionableError(
      'None of the requested configuration sections could be read.',
      suggestion:
          'The <section>/config endpoints are marked (verify); confirm them '
          'against this firmware (see backup/config_sections.dart).',
    );
  }

  final device = await _readDevice(client);
  final codec = (backupSecret == null || backupSecret.isEmpty)
      ? null
      : SecretCodec.generate(backupSecret);

  final BackupResult result;
  try {
    result = await BackupWriter(directory: directory, codec: codec).write(
      sections: sectionData,
      createdAt: DateTime.now().toUtc(),
      device: device,
      apiVersion: client.apiVersion,
      label: label,
    );
  } on FileSystemException catch (failure) {
    return actionableError(
      'Could not write the backup: ${failure.message}.',
      suggestion:
          'Check that "$rawPath" is writable and the disk has free space.',
    );
  }

  switch (result) {
    case BackupNeedsSecret(:final sections):
      return actionableError(
        'The configuration contains secret values but no backup secret is '
        'configured, so nothing was written.',
        suggestion:
            'Set --backup-secret (or TELTONIKA_BACKUP_SECRET) and re-run '
            'save-state. Sections with secrets: ${sections.join(", ")}.',
      );
    case BackupWritten(:final manifest, directory: final dir, label: final lbl):
      return jsonResult({
        'operation': 'save-state',
        'path': dir,
        if (lbl != null && lbl.isNotEmpty) 'label': lbl,
        'encrypted': manifest.encryption != null,
        'total_sections': manifest.files.length,
        'total_encrypted_fields': manifest.files.fold<int>(
          0,
          (sum, file) => sum + file.encryptedFieldCount,
        ),
        'files': [
          for (final file in manifest.files)
            {
              'name': file.name,
              'section': file.section,
              'encrypted_fields': file.encryptedFieldCount,
              'sha256': file.sha256,
            },
        ],
        'manifest': 'manifest.yaml',
        if (skipped.isNotEmpty) 'skipped_sections': skipped,
      });
  }
}

Future<CallToolResult> _restoreState(
  RutosRestClient client,
  Map<String, dynamic> args, {
  String? backupSecret,
  String? backupRoot,
}) async {
  final rawPath = (args['path'] as String?)?.trim();
  if (rawPath == null || rawPath.isEmpty) {
    return actionableError(
      'restore-state requires a backup "path".',
      suggestion: 'Provide the directory created by save-state.',
    );
  }
  final pathError = validateBackupPath(rawPath);
  if (pathError != null) {
    return actionableError(
      'Invalid path: $pathError.',
      suggestion:
          'Use a plain absolute or relative directory path without ".." '
          'segments.',
    );
  }
  final rootError = validateBackupRoot(rawPath, backupRoot);
  if (rootError != null) {
    return actionableError(
      rootError,
      suggestion: 'Choose a path inside the configured backup root.',
    );
  }
  final directory = Directory(rawPath);
  if (!await directory.exists()) {
    return actionableError(
      'The backup directory "$rawPath" does not exist.',
      suggestion: 'Check the path points at a folder created by save-state.',
    );
  }

  final requested = parseSectionList(args['sections']);
  for (final name in requested) {
    if (configSectionByName(name) == null) {
      return actionableError(
        'Unknown section "$name".',
        suggestion:
            'Valid sections: ${configSections.map((s) => s.name).join(", ")}.',
      );
    }
  }

  final dryRun = args['dry_run'] == true;
  final confirm = args['confirm'] == true;

  final RestoreLoad loaded;
  try {
    loaded = await BackupReader(
      directory: directory,
      backupSecret: backupSecret,
    ).load(onlySections: requested.isEmpty ? null : requested);
  } on FileSystemException catch (failure) {
    return actionableError(
      'Could not read the backup: ${failure.message}.',
      suggestion: 'Check that "$rawPath" is readable.',
    );
  }

  switch (loaded) {
    case RestoreError(:final message, :final suggestion):
      return actionableError(message, suggestion: suggestion);
    case RestoreLoaded(:final sections, :final warnings):
      final ordered = _orderByRestoreRank(sections);
      const disruptionWarning =
          'Applying overwrites the live configuration and may drop the '
          'management connection mid-restore (network/mobile/firewall); a '
          'reboot may be required.';

      if (dryRun) {
        return jsonResult({
          'operation': 'restore-state',
          'dry_run': true,
          'path': rawPath,
          'total_sections': ordered.length,
          'would_apply': [
            for (final section in ordered)
              {
                'section': section.name,
                'endpoint': configSectionByName(section.name)?.endpoint,
                'decrypted_fields': section.decryptedFieldCount,
              },
          ],
          'warnings': [...warnings, disruptionWarning],
          'note': 'Re-run with dry_run:false and confirm:true to apply.',
        });
      }

      if (!confirm) {
        return actionableError(
          'restore-state would overwrite the live device configuration and was '
          'not applied.',
          suggestion:
              'Re-run with confirm: true to apply, or dry_run: true to preview '
              'first. $disruptionWarning',
        );
      }

      final results = <Map<String, dynamic>>[];
      var failures = 0;
      for (final section in ordered) {
        try {
          // PUT the payload to the catalogue endpoint (single source of truth);
          // fall back to the legacy name-derived path for uncatalogued sections.
          final endpoint =
              configSectionByName(section.name)?.endpoint ??
              '${section.name}/config';
          await client.putConfig(
            endpoint,
            section.data ?? const <String, dynamic>{},
          );
          results.add({
            'section': section.name,
            'status': 'applied',
            'decrypted_fields': section.decryptedFieldCount,
          });
        } on HttpFailure catch (failure) {
          failures++;
          results.add({
            'section': section.name,
            'status': 'failed',
            'http_status': failure.statusCode,
          });
        } on ConnectionFailure {
          failures++;
          results.add({
            'section': section.name,
            'status': 'failed',
            'error': 'connection lost (the restore may have dropped the link)',
          });
        }
      }

      return jsonResult({
        'operation': 'restore-state',
        'applied': failures == 0,
        'path': rawPath,
        'total_sections': ordered.length,
        'failures': failures,
        'sections': results,
        if (warnings.isNotEmpty) 'warnings': warnings,
        if (failures > 0)
          'note':
              'Some sections failed to apply; the device may be partially '
              'restored. Restore connectivity and re-run (optionally with a '
              'sections subset).',
      });
  }
}

/// Reads best-effort, redacted device identity for the manifest.
///
/// Device metadata is non-critical; any failure yields an empty [BackupDevice].
Future<BackupDevice> _readDevice(RutosRestClient client) async {
  try {
    final raw =
        firstModem(await client.getJson('system/device/status')) ??
        const <String, dynamic>{};
    final serial = pickString(raw, ['serial', 'serial_number', 'sn']);
    return BackupDevice(
      model: pickString(raw, ['model', 'name', 'device']),
      firmware: pickString(raw, ['firmware', 'fw_version', 'version']),
      serialRedacted: serial == null
          ? null
          : BackupManifest.redactSerial(serial),
    );
  } catch (_) {
    return const BackupDevice();
  }
}

/// Orders [sections] by their catalogue [ConfigSection.restoreRank] (ascending);
/// sections not in the catalogue are applied last.
List<RestoreSection> _orderByRestoreRank(List<RestoreSection> sections) {
  final ordered = [...sections];
  ordered.sort((a, b) {
    final ra = configSectionByName(a.name)?.restoreRank ?? (1 << 30);
    final rb = configSectionByName(b.name)?.restoreRank ?? (1 << 30);
    return ra.compareTo(rb);
  });
  return ordered;
}

/// Parses a `sections` argument: a comma-separated string or a list of names.
List<String> parseSectionList(Object? value) {
  if (value is List) {
    return value.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
  }
  if (value is String) {
    return value
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  return const [];
}

/// Validates a backup target [path]. Returns an error string, or null if OK.
String? validateBackupPath(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return 'path must not be empty';
  final segments = trimmed.split(RegExp(r'[/\\]'));
  if (segments.contains('..')) return 'path must not contain ".." segments';
  return null;
}

/// Validates a backup [path] against an optional [root] scope.
///
/// Returns `null` when [root] is null/empty (no restriction) or when [path]
/// resolves inside [root]; otherwise returns an actionable error message.
///
/// Both paths are made absolute (relative paths resolve against the current
/// working directory) and normalised (`.`/`..` collapsed). Symlinks are NOT
/// resolved, so a symlink inside the root that points elsewhere is accepted —
/// the check guards against accidental out-of-root writes, not a hostile
/// operator.
String? validateBackupRoot(String path, String? root) {
  if (root == null || root.trim().isEmpty) return null;
  final normalizedRoot = _absoluteNormalized(root);
  final normalizedPath = _absoluteNormalized(path);
  final sep = Platform.pathSeparator;
  final rootPrefix = normalizedRoot.endsWith(sep)
      ? normalizedRoot
      : '$normalizedRoot$sep';
  if (normalizedPath == normalizedRoot ||
      normalizedPath.startsWith(rootPrefix)) {
    return null;
  }
  return 'The backup path must be inside the configured backup root '
      '"$normalizedRoot".';
}

/// Resolves [path] to an absolute, normalised filesystem path (no trailing
/// separator, `.`/`..` collapsed). Symlinks are left unresolved.
String _absoluteNormalized(String path) {
  final absolute = Directory(path).absolute.path;
  var normalized = Uri.file(absolute).normalizePath().toFilePath();
  final sep = Platform.pathSeparator;
  while (normalized.length > 1 && normalized.endsWith(sep)) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}
