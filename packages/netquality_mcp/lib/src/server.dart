// netquality MCP server.
//
// Exposes a single `netquality` tool whose `operation` enum dispatches to
// connectivity-quality probes, built on the shared `mcp_core` OperationRouter.
// During scaffolding every operation is a "not implemented yet" placeholder
// that still declares its real name/description/parameters. See
// docs/netquality-mcp-design.md for the operation catalogue and endpoint
// mapping.

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import 'config.dart';
import 'operations/handler_support.dart';

/// Builds the nine operations of the `netquality` tool.
///
/// [config] supplies endpoint defaults/overrides to the probe implementations;
/// the current placeholders do not yet consult it.
List<Operation> _buildOperations(NetQualityConfig config) => <Operation>[
      pendingOperation(
        'latency',
        'Measure round-trip latency, jitter and packet loss to the configured '
            'targets.',
        schema: {
          'samples': JsonSchema.integer(
            description: 'Number of latency samples to take. Default: 10.',
          ),
          'interval_ms': JsonSchema.integer(
            description: 'Delay between samples in milliseconds. Default: 200.',
          ),
          'target': JsonSchema.string(
            description: 'Override target as host:port for this call.',
          ),
        },
      ),
      pendingOperation(
        'dns',
        'Measure DNS resolution time and success across resolvers and domains.',
        schema: {
          'domain': JsonSchema.string(
            description: 'Single domain to resolve (default: configured set).',
          ),
          'resolver': JsonSchema.string(
            description: 'Single DoH resolver URL (default: configured set).',
          ),
        },
      ),
      pendingOperation(
        'download',
        'Measure downlink throughput (consumes data).',
        schema: {
          'bytes': JsonSchema.integer(
            description: 'Payload size in bytes. Default: 10000000 (10 MB).',
          ),
        },
      ),
      pendingOperation(
        'upload',
        'Measure uplink throughput (consumes data).',
        schema: {
          'bytes': JsonSchema.integer(
            description: 'Payload size in bytes. Default: 5000000 (5 MB).',
          ),
        },
      ),
      pendingOperation(
        'spot-check',
        'Run a composite, quality-rated QoS snapshot (latency + DNS, plus '
            'throughput unless disabled).',
        schema: {
          'throughput': JsonSchema.boolean(
            description: 'Include download/upload throughput. Default: true.',
          ),
          'download_bytes': JsonSchema.integer(
            description: 'Override the download payload size in bytes.',
          ),
          'upload_bytes': JsonSchema.integer(
            description: 'Override the upload payload size in bytes.',
          ),
        },
      ),
      pendingOperation(
        'stability-start',
        'Start a background stability monitor and return a session_id.',
        schema: {
          'duration_minutes': JsonSchema.integer(
            description: 'How long to run (0 = until stopped). Default: 60.',
          ),
          'interval_seconds': JsonSchema.integer(
            description: 'Seconds between probe ticks. Default: 30.',
          ),
          'throughput': JsonSchema.boolean(
            description:
                'Include throughput probes (consumes data). Default: false.',
          ),
        },
      ),
      pendingOperation(
        'stability-status',
        'Report a session\'s rolling stats and new incidents since a cursor.',
        schema: {
          'session_id': JsonSchema.string(
            description: 'The session returned by stability-start.',
          ),
          'cursor': JsonSchema.integer(
            description: 'Return only incidents recorded after this cursor.',
          ),
        },
      ),
      pendingOperation(
        'stability-stop',
        'Stop a monitor session and return its final verdict.',
        schema: {
          'session_id': JsonSchema.string(
            description: 'The session to stop.',
          ),
        },
      ),
      pendingOperation(
        'stability-list',
        'List known stability-monitor sessions and their state.',
      ),
    ];

/// Builds the `netquality` [OperationRouter].
///
/// Exposed for testing the operation surface and dispatch behaviour without
/// standing up an [McpServer]. [config] defaults to the public defaults.
OperationRouter buildNetQualityRouter({NetQualityConfig? config}) {
  return OperationRouter(
    toolName: 'netquality',
    toolDescription:
        'Measure internet connectivity quality and stability from this machine '
        'against zero-setup public endpoints. Spot operations (latency, dns, '
        'download, upload, spot-check) return a quality-rated snapshot; '
        'stability operations (stability-start/status/stop/list) run a '
        'long-lived background monitor that catches intermittent drops.',
  )..registerAll(_buildOperations(config ?? const NetQualityConfig()));
}

/// All operation names exposed by the `netquality` tool, in registration order.
final List<String> netQualityOperations =
    _buildOperations(const NetQualityConfig())
        .map((op) => op.name)
        .toList(growable: false);

/// Operations that disrupt the live system and require `confirm: true`.
///
/// None currently — every netquality operation is a measurement.
final List<String> disruptiveOperations =
    _buildOperations(const NetQualityConfig())
        .where((op) => op.disruptive)
        .map((op) => op.name)
        .toList(growable: false);

/// Creates and configures the netquality MCP server.
McpServer createNetQualityServer([NetQualityConfig? config]) {
  final server = McpServer(
    Implementation(name: 'netquality-mcp', version: '0.1.0'),
  );
  buildNetQualityRouter(config: config).registerOn(server);
  return server;
}
