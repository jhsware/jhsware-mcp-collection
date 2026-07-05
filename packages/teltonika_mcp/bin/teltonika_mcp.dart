import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:teltonika_mcp/teltonika_mcp.dart';

Future<void> main(List<String> arguments) async {
  final ServerConfig config;
  try {
    config = ServerConfig.parse(arguments, env: Platform.environment);
  } on FormatException catch (error) {
    stderr.writeln('Configuration error: ${error.message}');
    stderr.writeln(
      'Provide --host, --username and --password (or the TELTONIKA_HOST, '
      'TELTONIKA_USERNAME and TELTONIKA_PASSWORD environment variables). '
      'Optional: --insecure-tls, --api-version, --backup-secret, '
      '--backup-root (restrict save-state/restore-state paths to a '
      'directory), --log-path / --ping-path (override the (verify) '
      'system-log and ping REST paths for this firmware).',
    );
    exitCode = 64; // EX_USAGE
    return;
  }

  // REST path overrides (see docs/live-verification-checklist.md): let a
  // supervised verification session correct the (verify) endpoints without a
  // rebuild.
  final flags = parseFlagArgs(arguments);
  String? pathOverride(String flag, String envSuffix) {
    final value =
        flags.scalars[flag] ?? Platform.environment['TELTONIKA_$envSuffix'];
    return (value == null || value.isEmpty) ? null : value;
  }

  final server = createTeltonikaServer(
    config,
    pathOverride('log-path', 'LOG_PATH'),
    pathOverride('ping-path', 'PING_PATH'),
  );
  await runStdioServer(
    server,
    startupMessage: 'Teltonika MCP server running on stdio',
  );
}
