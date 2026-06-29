import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../backup/backup_manifest.dart';
import '../backup/backup_writer.dart';
import '../backup/config_sections.dart';
import '../model/parsing.dart';
import '../rutos/rest_client.dart';
import 'handler_support.dart';
import 'signal.dart' show firstModem;

/// The state backup/restore operation group on the `teltonika` tool.
///
/// Currently exposes `save-state`. [backupSecret] is the passphrase used to
/// encrypt sensitive values; when null (no `--backup-secret`) the operation
/// refuses to back up a configuration that contains secret plaintext.
List<Operation> stateOperations(
  RutosRestClient? client, {
  String? backupSecret,
}) {
  return <Operation>[
    Operation(
      name: 'save-state',
      description:
          'Back up the full device configuration into a folder of '
          'human-readable YAML files (one per section), encrypting sensitive '
          'values in place. Reads only — it does not change the device.',
      schema: {
        'path': JsonSchema.string(
          description:
              'Target directory on the MCP host to write the backup into '
              '(created if absent). Required for save-state.',
        ),
        'sections': JsonSchema.string(
          description:
              'Optional comma-separated subset of config sections to back up '
              '(save-state). Default: all catalogued sections.',
        ),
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
        (c, args) => _saveState(c, args, backupSecret: backupSecret),
      ),
    ),
  ];
}

Future<CallToolResult> _saveState(
  RutosRestClient client,
  Map<String, dynamic> args, {
  String? backupSecret,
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
      sectionData[section.name] = await client.getConfig(section.name);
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
