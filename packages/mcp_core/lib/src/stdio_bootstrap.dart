import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';

/// Connects [server] to a stdio transport and returns once connected.
///
/// stdout is owned by the MCP protocol, so [startupMessage], when provided, is
/// written to stderr after the transport connects. A custom [transport] may be
/// supplied (defaults to [StdioServerTransport]).
Future<void> runStdioServer(
  McpServer server, {
  StdioServerTransport? transport,
  String? startupMessage,
}) async {
  final activeTransport = transport ?? StdioServerTransport();
  await server.connect(activeTransport);
  if (startupMessage != null) {
    stderr.writeln(startupMessage);
  }
}
