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
      '--backup-root (restrict save-state/restore-state paths to a directory).',
    );
    exitCode = 64; // EX_USAGE
    return;
  }

  final server = createTeltonikaServer(config);
  await runStdioServer(
    server,
    startupMessage: 'Teltonika MCP server running on stdio',
  );
}
