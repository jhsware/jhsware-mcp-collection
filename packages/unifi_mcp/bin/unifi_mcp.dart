import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';

import 'package:unifi_mcp/unifi_mcp.dart';

void main(List<String> arguments) async {
  final server = createUnifiServer();
  final transport = StdioServerTransport();
  await server.connect(transport);
  stderr.writeln('UniFi MCP server running on stdio');
}
