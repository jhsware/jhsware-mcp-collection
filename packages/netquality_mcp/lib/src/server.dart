// netquality MCP server.
//
// Exposes a single `netquality` tool whose `operation` enum dispatches to
// connectivity-quality probes, built on the shared `mcp_core` OperationRouter.
// Spot operations (latency/dns/download/upload/spot-check) return a
// quality-rated snapshot; stability operations (stability-start/status/stop/
// list) run a long-lived background monitor. All network access is behind an
// injected http.Client + Clock so the tool is testable offline. See
// docs/netquality-mcp-design.md for the operation catalogue.

import 'package:http/http.dart' as http;
import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import 'config.dart';
import 'operations/spot.dart';
import 'operations/stability.dart';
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

/// Builds all nine operations: the spot operations plus the stability
/// operations (sharing [registry]).
List<Operation> _buildOperations(
  NetQualityConfig config,
  SpotProbes probes,
  Clock clock,
  MonitorRegistry registry,
  Sleep? sleep,
) =>
    <Operation>[
      ...spotOperations(config, probes),
      ...stabilityOperations(config, probes, clock, registry, sleep: sleep),
    ];

/// Builds the `netquality` [OperationRouter].
///
/// Exposed for testing the operation surface and dispatch behaviour without an
/// [McpServer]. Network access uses [client] (default a real [http.Client]) and
/// [clock] (default [SystemClock]); individual probes can be overridden with
/// [latencyProbe]/[dnsProbe]/[throughputProbe], and the stability monitor's
/// [sleep] and session [registry] can be injected so tests run fully offline.
OperationRouter buildNetQualityRouter({
  NetQualityConfig? config,
  http.Client? client,
  Clock? clock,
  LatencyProbe? latencyProbe,
  DnsProbe? dnsProbe,
  ThroughputProbe? throughputProbe,
  MonitorRegistry? registry,
  Sleep? sleep,
}) {
  final cfg = config ?? const NetQualityConfig();
  final activeClock = clock ?? SystemClock();
  final probes = _probesFor(
    cfg,
    client ?? http.Client(),
    activeClock,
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
  )..registerAll(
      _buildOperations(cfg, probes, activeClock, registry ?? MonitorRegistry(),
          sleep),
    );
}

/// The operation surface, computed once from a single throwaway router.
///
/// Building a router constructs probes over an `http.Client`; we build it once
/// here with a client we close immediately so the import-time computation of
/// [netQualityOperations]/[disruptiveOperations] never leaks two open clients.
final ({List<String> names, List<String> disruptive}) _opSurface =
    _computeOpSurface();

({List<String> names, List<String> disruptive}) _computeOpSurface() {
  final client = http.Client();
  try {
    final router = buildNetQualityRouter(client: client);
    return (
      names: router.operationNames,
      disruptive: router.disruptiveOperations,
    );
  } finally {
    client.close();
  }
}

/// All operation names exposed by the `netquality` tool, in registration order.
final List<String> netQualityOperations = _opSurface.names;

/// Operations that disrupt the live system and require `confirm: true`.
///
/// None currently — every netquality operation is a measurement.
final List<String> disruptiveOperations = _opSurface.disruptive;

/// Creates and configures the netquality MCP server.
McpServer createNetQualityServer([NetQualityConfig? config]) {
  final server = McpServer(
    Implementation(name: 'netquality-mcp', version: '0.1.0'),
  );
  buildNetQualityRouter(config: config).registerOn(server);
  return server;
}
