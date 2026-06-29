// netquality MCP server.
//
// Exposes a single `netquality` tool whose `operation` enum dispatches to
// connectivity-quality probes, built on the shared `mcp_core` OperationRouter.
// The spot operations (latency/dns/download/upload/spot-check) are implemented;
// the stability operations are placeholders pending later work. All network
// access is behind an injected http.Client + Clock so the tool is testable
// offline. See docs/netquality-mcp-design.md for the operation catalogue.

import 'package:http/http.dart' as http;
import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import 'config.dart';
import 'operations/handler_support.dart';
import 'operations/spot.dart';
import 'probes/dns_probe.dart';
import 'probes/latency_probe.dart';
import 'probes/probe.dart';
import 'probes/speed_probe.dart';

/// Builds the probe set for [config], using the injected [client]/[clock] and
/// honouring any individual probe override (used by tests to supply fakes).
SpotProbes _probesFor(
  NetQualityConfig config,
  http.Client client,
  Clock clock, {
  LatencyProbe? latencyProbe,
  DnsProbe? dnsProbe,
  ThroughputProbe? throughputProbe,
}) =>
    SpotProbes(
      latency: latencyProbe ?? SocketLatencyProbe(clock: clock),
      dns: dnsProbe ??
          DohDnsProbe(
            client: client,
            clock: clock,
            resolvers: config.dohResolvers,
          ),
      throughput: throughputProbe ??
          HttpThroughputProbe(
            client: client,
            clock: clock,
            downloadUrl: config.downloadUrl,
            uploadUrl: config.uploadUrl,
          ),
    );

/// Builds all nine operations: the implemented spot operations plus the
/// stability placeholders (implemented in later work).
List<Operation> _buildOperations(NetQualityConfig config, SpotProbes probes) =>
    <Operation>[
      ...spotOperations(config, probes),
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
/// Exposed for testing the operation surface and dispatch behaviour without an
/// [McpServer]. Network access uses [client] (default a real [http.Client]) and
/// [clock] (default [SystemClock]); individual probes can be overridden with
/// [latencyProbe]/[dnsProbe]/[throughputProbe] so tests run fully offline.
OperationRouter buildNetQualityRouter({
  NetQualityConfig? config,
  http.Client? client,
  Clock? clock,
  LatencyProbe? latencyProbe,
  DnsProbe? dnsProbe,
  ThroughputProbe? throughputProbe,
}) {
  final cfg = config ?? const NetQualityConfig();
  final probes = _probesFor(
    cfg,
    client ?? http.Client(),
    clock ?? SystemClock(),
    latencyProbe: latencyProbe,
    dnsProbe: dnsProbe,
    throughputProbe: throughputProbe,
  );
  return OperationRouter(
    toolName: 'netquality',
    toolDescription:
        'Measure internet connectivity quality and stability from this machine '
        'against zero-setup public endpoints. Spot operations (latency, dns, '
        'download, upload, spot-check) return a quality-rated snapshot; '
        'stability operations (stability-start/status/stop/list) run a '
        'long-lived background monitor that catches intermittent drops.',
  )..registerAll(_buildOperations(cfg, probes));
}

/// All operation names exposed by the `netquality` tool, in registration order.
final List<String> netQualityOperations =
    buildNetQualityRouter().operationNames;

/// Operations that disrupt the live system and require `confirm: true`.
///
/// None currently — every netquality operation is a measurement.
final List<String> disruptiveOperations =
    buildNetQualityRouter().disruptiveOperations;

/// Creates and configures the netquality MCP server.
McpServer createNetQualityServer([NetQualityConfig? config]) {
  final server = McpServer(
    Implementation(name: 'netquality-mcp', version: '0.1.0'),
  );
  buildNetQualityRouter(config: config).registerOn(server);
  return server;
}
