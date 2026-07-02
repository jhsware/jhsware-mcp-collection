import 'package:mcp_core/mcp_core.dart';

import '../format.dart';
import 'incident.dart';

/// The overall stability verdict for a monitored window.
enum StabilityVerdict {
  /// No incidents — the link held steady.
  stable,

  /// Occasional incidents, but not frequent.
  marginal,

  /// Frequent intermittent drops or sustained loss.
  unstable,
}

/// The final (or point-in-time) report for a monitor session.
class StabilityReport {
  /// Creates a report.
  StabilityReport({
    required this.sessionId,
    required this.state,
    required this.startedAt,
    required this.elapsed,
    required this.ticks,
    this.tickErrors = 0,
    required this.latencyStats,
    required this.latencySampleCount,
    required this.lossPercent,
    required this.dnsQueries,
    required this.dnsFailurePercent,
    required this.incidents,
    required this.incidentsTruncated,
    required this.samplesTruncated,
    required this.verdict,
    required this.summary,
    this.label,
    this.throughputMbps,
  });

  /// The session id.
  final String sessionId;

  /// Caller label, if any.
  final String? label;

  /// `running` or `finished`.
  final String state;

  /// When monitoring started.
  final DateTime startedAt;

  /// How long the session ran.
  final Duration elapsed;

  /// Number of probe ticks executed.
  final int ticks;

  /// Number of ticks in which a probe threw an unexpected error.
  final int tickErrors;

  /// Latency summary over the retained sample window.
  final Stats latencyStats;

  /// Number of retained latency samples.
  final int latencySampleCount;

  /// Latency probe loss as a percentage (0..100).
  final double lossPercent;

  /// Number of DNS queries attempted.
  final int dnsQueries;

  /// DNS failure rate as a percentage (0..100).
  final double dnsFailurePercent;

  /// Last sampled throughput in Mbps, or `null` when not sampled.
  final double? throughputMbps;

  /// All retained incidents, in open order.
  final List<Incident> incidents;

  /// Whether the incident list hit its retention cap.
  final bool incidentsTruncated;

  /// Whether the latency-sample window hit its retention cap.
  final bool samplesTruncated;

  /// The derived verdict.
  final StabilityVerdict verdict;

  /// A human-readable one-line summary.
  final String summary;

  /// A stable JSON view.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'session_id': sessionId,
        'label': label,
        'state': state,
        'started_at': startedAt.toIso8601String(),
        'elapsed_seconds': elapsed.inSeconds,
        'ticks': ticks,
        'tick_errors': tickErrors,
        'latency': <String, dynamic>{
          'samples': latencySampleCount,
          'loss_percent': roundTo(lossPercent),
          'stats': statsToJson(latencyStats),
        },
        'dns': <String, dynamic>{
          'queries': dnsQueries,
          'failure_percent': roundTo(dnsFailurePercent),
        },
        'throughput_mbps':
            throughputMbps == null ? null : roundTo(throughputMbps!),
        'incidents': incidents.map((i) => i.toJson()).toList(),
        'incident_count': incidents.length,
        'incidents_truncated': incidentsTruncated,
        'samples_truncated': samplesTruncated,
        'verdict': verdict.name,
        'summary': summary,
      };
}
