import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../config.dart';
import '../model/dns_result.dart';
import '../model/latency_result.dart';
import '../model/spot_report.dart';
import '../model/throughput_result.dart';
import '../probes/probe.dart';
import '../quality.dart';
import 'handler_support.dart';

/// Byte-size bounds for throughput probes.
const int _minBytes = 10000; // 10 KB
const int _maxBytes = 100000000; // 100 MB
const int _defaultDownloadBytes = 10000000; // 10 MB
const int _defaultUploadBytes = 5000000; // 5 MB

/// The probes the spot operations dispatch to (injected for testing).
class SpotProbes {
  /// Creates a probe set.
  SpotProbes({
    required this.latency,
    required this.dns,
    required this.throughput,
  });

  /// Latency probe.
  final LatencyProbe latency;

  /// DNS probe.
  final DnsProbe dns;

  /// Throughput probe.
  final ThroughputProbe throughput;
}

/// Probes [target] [samples] times and summarises the round-trip times.
///
/// The inter-sample delay is skipped when [intervalMs] is 0 (used by tests for
/// instant, deterministic runs).
Future<LatencySummary> _latencyFor(
  LatencyProbe probe,
  String target,
  int samples,
  int intervalMs,
) async {
  final rttMs = <double>[];
  var failures = 0;
  for (var i = 0; i < samples; i++) {
    final result = await probe.probe(target);
    if (result.success && result.rtt != null) {
      rttMs.add(result.rtt!.inMicroseconds / 1000.0);
    } else {
      failures++;
    }
    if (intervalMs > 0 && i < samples - 1) {
      await Future<void>.delayed(Duration(milliseconds: intervalMs));
    }
  }
  final loss = samples == 0 ? 0.0 : failures / samples * 100;
  return LatencySummary(
    target: target,
    sampleCount: samples,
    lossPercent: loss,
    rttMs: rttMs,
    stats: summarize(rttMs),
  );
}

/// Resolves every [domains] entry against every [resolvers] entry.
Future<DnsSummary> _dnsFor(
  DnsProbe probe,
  List<String> resolvers,
  List<String> domains,
) async {
  final entries = <DnsEntry>[];
  for (final resolver in resolvers) {
    for (final domain in domains) {
      final result = await probe.resolve(domain, resolver: resolver);
      entries.add(DnsEntry(
        resolver: resolver,
        domain: domain,
        success: result.success,
        ms: result.elapsed == null
            ? null
            : result.elapsed!.inMicroseconds / 1000.0,
        answers: result.answers,
        error: result.error,
      ));
    }
  }
  return DnsSummary(entries);
}

/// Runs one throughput probe in [direction] (`download` or `upload`).
Future<ThroughputSummary> _throughputFor(
  ThroughputProbe probe,
  String direction,
  int bytes,
) async {
  final result = direction == 'upload'
      ? await probe.upload(bytes)
      : await probe.download(bytes);
  return ThroughputSummary(
    direction: direction,
    bytes: result.bytes,
    elapsedMs: result.elapsed.inMicroseconds / 1000.0,
    mbps: result.mbps,
    success: result.success,
    error: result.error,
  );
}

Future<CallToolResult> _latency(
  NetQualityConfig config,
  LatencyProbe probe,
  Map<String, dynamic> args,
) async {
  final samples = clampLimit(args['samples'], fallback: 10, min: 1, max: 100);
  final intervalMs =
      clampLimit(args['interval_ms'], fallback: 200, min: 0, max: 60000);
  final override = (args['target'] as String?)?.trim();
  final targets = (override != null && override.isNotEmpty)
      ? <String>[override]
      : config.latencyTargets;
  if (targets.isEmpty) {
    return actionableError(
      'No latency targets are configured.',
      suggestion: 'Pass --latency-target host:port or the "target" argument.',
    );
  }
  final summaries = <LatencySummary>[];
  for (final target in targets) {
    summaries.add(await _latencyFor(probe, target, samples, intervalMs));
  }
  return jsonResult(<String, dynamic>{
    'operation': 'latency',
    'samples': samples,
    'interval_ms': intervalMs,
    'targets': summaries.map((s) => s.toJson()).toList(),
    'overall': NetQuality.worst(summaries.map((s) => s.rating)).name,
  });
}

Future<CallToolResult> _dns(
  NetQualityConfig config,
  DnsProbe probe,
  Map<String, dynamic> args,
) async {
  final domainOverride = (args['domain'] as String?)?.trim();
  final resolverOverride = (args['resolver'] as String?)?.trim();
  final domains = (domainOverride != null && domainOverride.isNotEmpty)
      ? <String>[domainOverride]
      : config.dnsTestDomains;
  final resolvers = (resolverOverride != null && resolverOverride.isNotEmpty)
      ? <String>[resolverOverride]
      : config.dohResolvers;
  if (resolvers.isEmpty || domains.isEmpty) {
    return actionableError(
      'No DNS resolvers or domains are configured.',
      suggestion: 'Pass --doh / --dns-domain or the "resolver"/"domain" '
          'arguments.',
    );
  }
  final summary = await _dnsFor(probe, resolvers, domains);
  return jsonResult(<String, dynamic>{'operation': 'dns', ...summary.toJson()});
}

Future<CallToolResult> _download(
  ThroughputProbe probe,
  Map<String, dynamic> args,
) async {
  final bytes = clampLimit(
    args['bytes'],
    fallback: _defaultDownloadBytes,
    min: _minBytes,
    max: _maxBytes,
  );
  final summary = await _throughputFor(probe, 'download', bytes);
  return jsonResult(
    <String, dynamic>{'operation': 'download', ...summary.toJson()},
  );
}

Future<CallToolResult> _upload(
  ThroughputProbe probe,
  Map<String, dynamic> args,
) async {
  final bytes = clampLimit(
    args['bytes'],
    fallback: _defaultUploadBytes,
    min: _minBytes,
    max: _maxBytes,
  );
  final summary = await _throughputFor(probe, 'upload', bytes);
  return jsonResult(
    <String, dynamic>{'operation': 'upload', ...summary.toJson()},
  );
}

Future<CallToolResult> _spotCheck(
  NetQualityConfig config,
  SpotProbes probes,
  Map<String, dynamic> args,
) async {
  final samples = clampLimit(args['samples'], fallback: 5, min: 1, max: 100);
  final intervalMs =
      clampLimit(args['interval_ms'], fallback: 200, min: 0, max: 60000);
  final skipSpeed = args['skip_speed'] == true;
  final target = config.latencyTargets.isNotEmpty
      ? config.latencyTargets.first
      : '1.1.1.1:443';
  final latency = await _latencyFor(probes.latency, target, samples, intervalMs);
  final dns = await _dnsFor(probes.dns, config.dohResolvers, config.dnsTestDomains);
  ThroughputSummary? download;
  ThroughputSummary? upload;
  if (!skipSpeed) {
    download = await _throughputFor(
      probes.throughput,
      'download',
      clampLimit(
        args['download_bytes'],
        fallback: _defaultDownloadBytes,
        min: _minBytes,
        max: _maxBytes,
      ),
    );
    upload = await _throughputFor(
      probes.throughput,
      'upload',
      clampLimit(
        args['upload_bytes'],
        fallback: _defaultUploadBytes,
        min: _minBytes,
        max: _maxBytes,
      ),
    );
  }
  final report =
      SpotReport(latency: latency, dns: dns, download: download, upload: upload);
  return jsonResult(
    <String, dynamic>{'operation': 'spot-check', ...report.toJson()},
  );
}

/// The spot-mode operations (`latency`, `dns`, `download`, `upload`,
/// `spot-check`) bound to [config] and [probes].
List<Operation> spotOperations(NetQualityConfig config, SpotProbes probes) =>
    <Operation>[
      Operation(
        name: 'latency',
        description: 'Measure round-trip latency, jitter and packet loss to '
            'the configured targets.',
        schema: {
          'samples': JsonSchema.integer(
            description: 'Number of latency samples (1–100). Default: '
                '10 (latency) / 5 (spot-check).',
          ),
          'interval_ms': JsonSchema.integer(
            description: 'Delay between latency samples in milliseconds. '
                'Default: 200.',
          ),
          'target': JsonSchema.string(
            description: 'Override the latency target host:port.',
          ),
        },
        handler: guarded((args) => _latency(config, probes.latency, args)),
      ),
      Operation(
        name: 'dns',
        description:
            'Measure DNS resolution time and success across resolvers and '
            'domains.',
        schema: {
          'domain': JsonSchema.string(
            description: 'Override the domain to resolve.',
          ),
          'resolver': JsonSchema.string(
            description: 'Override the DoH resolver URL.',
          ),
        },
        handler: guarded((args) => _dns(config, probes.dns, args)),
      ),
      Operation(
        name: 'download',
        description: 'Measure downlink throughput (consumes data).',
        schema: {
          'bytes': JsonSchema.integer(
            description: 'Payload size in bytes (10KB–100MB). Default: '
                '10000000 (download) / 5000000 (upload).',
          ),
        },
        handler: guarded((args) => _download(probes.throughput, args)),
      ),
      Operation(
        name: 'upload',
        description: 'Measure uplink throughput (consumes data).',
        schema: {
          'bytes': JsonSchema.integer(
            description: 'Payload size in bytes (10KB–100MB). Default: '
                '10000000 (download) / 5000000 (upload).',
          ),
        },
        handler: guarded((args) => _upload(probes.throughput, args)),
      ),
      Operation(
        name: 'spot-check',
        description: 'Run a composite, quality-rated QoS snapshot (latency + '
            'DNS, plus throughput unless skip_speed).',
        schema: {
          'samples': JsonSchema.integer(
            description: 'Number of latency samples (1–100). Default: '
                '10 (latency) / 5 (spot-check).',
          ),
          'interval_ms': JsonSchema.integer(
            description: 'Delay between latency samples in milliseconds. '
                'Default: 200.',
          ),
          'skip_speed': JsonSchema.boolean(
            description: 'Skip download/upload throughput (latency + DNS only). '
                'Default: false.',
          ),
          'download_bytes': JsonSchema.integer(
            description: 'Override the download payload size in bytes.',
          ),
          'upload_bytes': JsonSchema.integer(
            description: 'Override the upload payload size in bytes.',
          ),
        },
        handler: guarded((args) => _spotCheck(config, probes, args)),
      ),
    ];
