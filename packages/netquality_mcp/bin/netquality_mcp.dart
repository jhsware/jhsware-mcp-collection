import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:netquality_mcp/netquality_mcp.dart';

Future<void> main(List<String> arguments) async {
  // NetQualityConfig.parse never throws: with no arguments the server runs
  // against public defaults.
  final config = NetQualityConfig.parse(arguments, env: Platform.environment);
  final server = createNetQualityServer(config);
  await runStdioServer(
    server,
    startupMessage: 'netquality MCP server running on stdio',
  );
}
