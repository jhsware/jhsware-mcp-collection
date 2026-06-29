import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';

import 'package:teltonika_mcp/teltonika_mcp.dart';

void main(List<String> arguments) async {
  // TODO: parse --host / --username / --password / --insecure-tls (and the
  // TELTONIKA_* environment variables) and pass the router connection settings
  // into createTeltonikaServer(). See docs/teltonika-mcp-design.md.
  final server = createTeltonikaServer();
  final transport = StdioServerTransport();
  await server.connect(transport);
  stderr.writeln('Teltonika MCP server running on stdio');
}
