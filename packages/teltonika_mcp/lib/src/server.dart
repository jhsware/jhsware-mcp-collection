// Teltonika TCR100 MCP server.
//
// Exposes a single `teltonika` tool whose `operation` enum dispatches to RutOS
// REST API operations, built on the shared `mcp_core` OperationRouter. Each
// capability group lives under `operations/`; groups whose handlers are not yet
// implemented fall back to a "not implemented" placeholder. See
// docs/teltonika-mcp-design.md for the operation catalogue and REST mapping.

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import 'operations/band.dart';
import 'operations/connection.dart';
import 'operations/data.dart';
import 'operations/device.dart';
import 'operations/logs.dart';
import 'operations/signal.dart';
import 'operations/state.dart';
import 'operations/status.dart';
import 'rutos/rest_client.dart';

/// Builds the 25 operations (8 capability groups), binding handlers to [client]
/// and threading [backupSecret]/[backupRoot] into the state backup/restore
/// operations.
List<Operation> _buildOperations(
  RutosRestClient? client, {
  String? backupSecret,
  String? backupRoot,
}) => <Operation>[
  ...signalOperations(client),
  ...bandOperations(client),
  ...connectionOperations(client),
  ...dataFailoverOperations(client),
  ...deviceOperations(client),
  ...logOperations(client),
  ...statusOperations(client),
  ...stateOperations(
    client,
    backupSecret: backupSecret,
    backupRoot: backupRoot,
  ),
];

/// Builds the `teltonika` [OperationRouter], binding handlers to [client] and
/// threading [backupSecret]/[backupRoot] into the state operations.
///
/// Exposed for testing the operation surface and dispatch behaviour without
/// standing up an [McpServer]. With no [client], implemented operations return
/// an actionable "not configured" result.
OperationRouter buildTeltonikaRouter({
  RutosRestClient? client,
  String? backupSecret,
  String? backupRoot,
}) {
  return OperationRouter(
    toolName: 'teltonika',
    toolDescription:
        'Manage and optimise a Teltonika TCR100 LTE router via the RutOS REST '
        'API. Operations cover LTE signal/antenna tuning, band & operator '
        'control, passthrough/bridge mode and WiFi, data usage, failover, '
        'reboot, encrypted configuration backup (save-state), and read-only '
        'system-log access for diagnostics. Operations that disrupt the live '
        'connection require confirm: true.',
  )..registerAll(
    _buildOperations(
      client,
      backupSecret: backupSecret,
      backupRoot: backupRoot,
    ),
  );
}

/// All operation names exposed by the `teltonika` tool, in registration order.
final List<String> teltonikaOperations = _buildOperations(
  null,
).map((op) => op.name).toList(growable: false);

/// Operations that disrupt the live connection and therefore require
/// `confirm: true`.
final List<String> disruptiveOperations = _buildOperations(
  null,
).where((op) => op.disruptive).map((op) => op.name).toList(growable: false);

/// Creates and configures the Teltonika MCP server.
///
/// When [config] is provided a [RutosRestClient] is built from it and bound to
/// the implemented operation handlers (and its `backupSecret` threaded into
/// `save-state`); without it the tool still lists its operations but
/// implemented handlers report that no connection is configured. [logPath] /
/// [pingPath] override the client's (verify) system-log and ping REST paths
/// (`--log-path` / `--ping-path`, `TELTONIKA_LOG_PATH` / `TELTONIKA_PING_PATH`).
McpServer createTeltonikaServer([
  ServerConfig? config,
  String? logPath,
  String? pingPath,
]) {
  final client = config == null
      ? null
      : RutosRestClient(config: config, logPath: logPath, pingPath: pingPath);
  final server = McpServer(
    Implementation(name: 'teltonika-mcp', version: '0.1.0'),
  );
  buildTeltonikaRouter(
    client: client,
    backupSecret: config?.backupSecret,
    backupRoot: config?.backupRoot,
  ).registerOn(server);
  return server;
}
