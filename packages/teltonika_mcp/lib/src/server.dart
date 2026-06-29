// Teltonika TCR100 MCP server (scaffold).
//
// Exposes a single `teltonika` tool with an `operation` enum that will dispatch
// to RutOS REST API operations. This is a scaffold: the operation handlers are
// not implemented yet — each returns an actionable "not implemented" result
// that points at the design document. See docs/teltonika-mcp-design.md for the
// full operation catalogue and the REST endpoint mapping.

import 'package:mcp_dart/mcp_dart.dart';

/// All operation names exposed by the `teltonika` tool, grouped by capability.
const List<String> teltonikaOperations = <String>[
  // Signal & antenna tuning
  'signal-status',
  'signal-sample',
  'serving-cell',
  // Band & operator control
  'band-status',
  'set-band',
  'scan-operators',
  'set-operator',
  // Connection mode (passthrough / bridge / NAT) & WiFi
  'connection-mode-status',
  'set-connection-mode',
  'wifi-status',
  'set-wifi',
  // Data usage, failover & recovery
  'data-usage',
  'set-data-limit',
  'failover-status',
  'set-ping-reboot',
  'reboot',
  // Device & diagnostics
  'device-status',
  'firmware-status',
  'ping',
];

/// Operations that disrupt the live connection and therefore require
/// `confirm: true` before they will execute (documented here for the
/// implementation phase).
const List<String> disruptiveOperations = <String>[
  'set-band',
  'set-operator',
  'scan-operators',
  'set-connection-mode',
  'reboot',
];

/// Returns an actionable error as a [CallToolResult].
CallToolResult _actionableError(String message, String suggestion) {
  return CallToolResult.fromContent(
    [TextContent(text: 'Error: $message\nSuggestion: $suggestion')],
  );
}

/// Placeholder result for operations that are designed but not yet implemented.
CallToolResult _notImplemented(String operation) {
  return CallToolResult.fromContent([
    TextContent(
      text: 'The "$operation" operation is defined in the teltonika_mcp design '
          'but is not implemented yet.\n'
          'See packages/teltonika_mcp/docs/teltonika-mcp-design.md for the '
          'REST endpoint mapping and the planned behaviour.',
    ),
  ]);
}

/// Creates and configures the Teltonika MCP server (scaffold).
///
/// In the full implementation this factory will accept the router connection
/// settings (host, credentials, TLS options), own a REST client that logs in
/// and caches the bearer token, and dispatch each operation to the appropriate
/// RutOS endpoint. For now the tool is registered with its full input schema
/// and every operation returns a "not implemented" result.
McpServer createTeltonikaServer() {
  final server = McpServer(
    Implementation(name: 'teltonika-mcp', version: '0.1.0'),
  );

  server.registerTool(
    'teltonika',
    description:
        'Manage and optimise a Teltonika TCR100 LTE router via the RutOS REST '
        'API. Operations cover LTE signal/antenna tuning, band & operator '
        'control, passthrough/bridge mode and WiFi, data usage, failover and '
        'reboot. NOTE: this build is a scaffold — operations are not yet '
        'implemented (see the design document).',
    inputSchema: ToolInputSchema(
      properties: {
        'operation': JsonSchema.string(
          description: 'The operation to perform.',
          enumValues: teltonikaOperations,
        ),
        'samples': JsonSchema.integer(
          description:
              'Number of signal samples to take (for signal-sample). '
              'Default: 5.',
        ),
        'interval_ms': JsonSchema.integer(
          description:
              'Delay between samples in milliseconds (for signal-sample). '
              'Default: 1000.',
        ),
        'bands': JsonSchema.string(
          description:
              'Comma-separated list of LTE bands to lock to (for set-band), '
              'e.g. "B3,B7,B20". Use "auto" to clear the lock.',
        ),
        'operator_code': JsonSchema.string(
          description:
              'PLMN / operator numeric code (MCC+MNC) to select for '
              'set-operator. Use "auto" for automatic selection.',
        ),
        'mode': JsonSchema.string(
          description:
              'Mobile connection mode for set-connection-mode: '
              '"nat", "bridge" or "passthrough".',
        ),
        'mac': JsonSchema.string(
          description:
              'Target device MAC address that should receive the public IP '
              '(for set-connection-mode in bridge/passthrough mode) — '
              'typically the UniFi router WAN MAC.',
        ),
        'radio': JsonSchema.string(
          description:
              'WiFi radio to act on for set-wifi: "2g", "5g" or "all".',
        ),
        'enabled': JsonSchema.boolean(
          description:
              'Enable (true) or disable (false) the target (for set-wifi).',
        ),
        'ssid': JsonSchema.string(
          description: 'WiFi SSID to set (for set-wifi).',
        ),
        'password': JsonSchema.string(
          description: 'WiFi password to set (for set-wifi).',
        ),
        'limit_mb': JsonSchema.integer(
          description:
              'Monthly mobile data limit in megabytes (for set-data-limit). '
              '0 disables the limit.',
        ),
        'warning_percent': JsonSchema.integer(
          description:
              'Percentage of the data limit at which to warn '
              '(for set-data-limit). Default: 80.',
        ),
        'host': JsonSchema.string(
          description:
              'Ping target host/IP (for set-ping-reboot / ping). '
              'Default: 8.8.8.8.',
        ),
        'confirm': JsonSchema.boolean(
          description:
              'Required (true) to execute operations that disrupt the '
              'connection: ${disruptiveOperations.join(", ")}.',
        ),
      },
      required: ['operation'],
    ),
    callback: (args, extra) async {
      final operation = args['operation'] as String?;
      if (operation == null) {
        return _actionableError(
          'operation parameter is required.',
          'Provide one of: ${teltonikaOperations.join(", ")}',
        );
      }
      if (!teltonikaOperations.contains(operation)) {
        return _actionableError(
          'Unknown operation "$operation".',
          'Valid operations: ${teltonikaOperations.join(", ")}',
        );
      }
      return _notImplemented(operation);
    },
  );

  return server;
}
