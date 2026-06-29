// Teltonika TCR100 MCP server.
//
// Exposes a single `teltonika` tool whose `operation` enum dispatches to RutOS
// REST API operations, built on the shared `mcp_core` OperationRouter. The
// operation handlers are not implemented yet — each returns an actionable "not
// implemented" result that points at the design document. See
// docs/teltonika-mcp-design.md for the full operation catalogue and the REST
// endpoint mapping.

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

/// Builds the not-yet-implemented handler for [operation].
OperationHandler _notImplemented(String operation) {
  return (args) async => textResult(
        'The "$operation" operation is defined in the teltonika_mcp design but '
        'is not implemented yet.\n'
        'See packages/teltonika_mcp/docs/teltonika-mcp-design.md for the REST '
        'endpoint mapping and the planned behaviour.',
      );
}

/// The 19 operations exposed by the `teltonika` tool, in registration order.
///
/// Handlers are not-implemented placeholders until the RutOS REST client lands;
/// the schema fragments below mirror the documented parameter surface exactly.
List<Operation> _buildOperations() {
  Operation op(
    String name,
    String description, {
    Map<String, JsonSchema> schema = const {},
    bool disruptive = false,
  }) =>
      Operation(
        name: name,
        description: description,
        schema: schema,
        disruptive: disruptive,
        handler: _notImplemented(name),
      );

  return <Operation>[
    // Signal & antenna tuning.
    op('signal-status', 'Show the current LTE signal metrics (RSRP/RSRQ/SINR).'),
    op(
      'signal-sample',
      'Sample signal metrics repeatedly to help aim the external antenna.',
      schema: {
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
      },
    ),
    op('serving-cell', 'Show the current serving cell / tower details.'),
    // Band & operator control.
    op('band-status', 'Show the active LTE bands and any current band lock.'),
    op(
      'set-band',
      'Lock the modem to specific LTE bands.',
      schema: {
        'bands': JsonSchema.string(
          description:
              'Comma-separated list of LTE bands to lock to (for set-band), '
              'e.g. "B3,B7,B20". Use "auto" to clear the lock.',
        ),
      },
      disruptive: true,
    ),
    op(
      'scan-operators',
      'Scan for available mobile operators (briefly drops the connection).',
      disruptive: true,
    ),
    op(
      'set-operator',
      'Select a mobile operator by PLMN code.',
      schema: {
        'operator_code': JsonSchema.string(
          description:
              'PLMN / operator numeric code (MCC+MNC) to select for '
              'set-operator. Use "auto" for automatic selection.',
        ),
      },
      disruptive: true,
    ),
    // Connection mode (passthrough / bridge / NAT) & WiFi.
    op('connection-mode-status', 'Show the current mobile connection mode.'),
    op(
      'set-connection-mode',
      'Set the mobile connection mode (nat / bridge / passthrough).',
      schema: {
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
      },
      disruptive: true,
    ),
    op('wifi-status', 'Show the WiFi radio and SSID status.'),
    op(
      'set-wifi',
      'Enable, disable or reconfigure a WiFi radio.',
      schema: {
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
      },
    ),
    // Data usage, failover & recovery.
    op('data-usage', 'Show mobile data usage for the current period.'),
    op(
      'set-data-limit',
      'Set the monthly mobile data limit and warning threshold.',
      schema: {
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
      },
    ),
    op('failover-status', 'Show the mobile failover / backup-link status.'),
    op(
      'set-ping-reboot',
      'Configure the ping-reboot watchdog.',
      schema: {
        'host': JsonSchema.string(
          description:
              'Ping target host/IP (for set-ping-reboot / ping). '
              'Default: 8.8.8.8.',
        ),
      },
    ),
    op('reboot', 'Reboot the router (drops all connectivity).', disruptive: true),
    // Device & diagnostics.
    op('device-status', 'Show device identity, uptime and resource usage.'),
    op('firmware-status', 'Show the installed firmware and update availability.'),
    op(
      'ping',
      'Ping a host from the router.',
      schema: {
        'host': JsonSchema.string(
          description:
              'Ping target host/IP (for set-ping-reboot / ping). '
              'Default: 8.8.8.8.',
        ),
      },
    ),
  ];
}

/// Builds the `teltonika` [OperationRouter] (handlers not implemented yet).
///
/// Exposed for testing the operation surface and dispatch behaviour without
/// standing up an [McpServer].
OperationRouter buildTeltonikaRouter() {
  return OperationRouter(
    toolName: 'teltonika',
    toolDescription:
        'Manage and optimise a Teltonika TCR100 LTE router via the RutOS REST '
        'API. Operations cover LTE signal/antenna tuning, band & operator '
        'control, passthrough/bridge mode and WiFi, data usage, failover and '
        'reboot. Operations that disrupt the live connection require '
        'confirm: true. NOTE: operation handlers are not implemented yet (see '
        'the design document).',
  )..registerAll(_buildOperations());
}

/// All operation names exposed by the `teltonika` tool, in registration order.
final List<String> teltonikaOperations =
    _buildOperations().map((op) => op.name).toList(growable: false);

/// Operations that disrupt the live connection and therefore require
/// `confirm: true`.
final List<String> disruptiveOperations = _buildOperations()
    .where((op) => op.disruptive)
    .map((op) => op.name)
    .toList(growable: false);

/// Creates and configures the Teltonika MCP server.
///
/// [config] carries the router connection settings; it is accepted now so the
/// `bin/` entry point can pass it, and will be threaded into the RutOS REST
/// client and operation handlers in a later iteration. For now every operation
/// returns an actionable "not implemented" result.
McpServer createTeltonikaServer([ServerConfig? config]) {
  final server = McpServer(
    Implementation(name: 'teltonika-mcp', version: '0.1.0'),
  );
  buildTeltonikaRouter().registerOn(server);
  return server;
}
