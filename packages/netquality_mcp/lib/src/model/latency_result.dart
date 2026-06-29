import 'package:mcp_core/mcp_core.dart';

import '../format.dart';
import '../quality.dart';

/// Per-target latency metrics produced by the `latency` operation.
class LatencySummary {
  /// Creates a latency summary for a single target.
  LatencySummary({
    required this.target,
    required this.sampleCount,
    required this.lossPercent,
    required this.rttMs,
    required this.stats,
  });

  /// The probed `host:port` target.
  final String target;

  /// Number of probes attempted.
  final int sampleCount;

  /// Percentage of probes that failed (0..100).
  final double lossPercent;

  /// Successful round-trip times in milliseconds, in probe order.
  final List<double> rttMs;

  /// Summary statistics over [rttMs].
  final Stats stats;

  /// The overall rating: the worst of latency (avg), jitter and loss.
  QualityRating get rating => NetQuality.worst(<QualityRating>[
        NetQuality.latencyMs(stats.avg),
        NetQuality.jitterMs(stats.jitter),
        NetQuality.lossPercent(lossPercent),
      ]);

  /// A stable JSON view (numbers rounded for golden tests).
  Map<String, dynamic> toJson() => <String, dynamic>{
        'target': target,
        'samples': sampleCount,
        'loss_percent': roundTo(lossPercent),
        'rtt_ms': rttMs.map((ms) => roundTo(ms)).toList(),
        'stats': statsToJson(stats),
        'rating': rating.name,
      };
}
