// Placeholder UniFi MCP server. Not implemented yet.

import 'package:mcp_dart/mcp_dart.dart';

/// Creates the (placeholder) UniFi MCP server.
McpServer createUnifiServer() {
  final server = McpServer(
    Implementation(name: 'unifi-mcp', version: '0.0.1'),
  );

  server.registerTool(
    'unifi',
    description: 'Placeholder UniFi MCP server. Not implemented yet.',
    inputSchema: ToolInputSchema(
      properties: {
        'operation': JsonSchema.string(
          description: 'The operation to perform.',
          enumValues: const ['status'],
        ),
      },
      required: ['operation'],
    ),
    callback: (args, extra) async {
      return CallToolResult.fromContent([
        TextContent(
          text: 'unifi_mcp is a placeholder and is not implemented yet.',
        ),
      ]);
    },
  );

  return server;
}
