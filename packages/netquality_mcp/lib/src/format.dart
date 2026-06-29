import 'package:mcp_core/mcp_core.dart';

/// Rounds [value] to [places] decimal places (default 3).
///
/// Used so probe outputs (Mbps, milliseconds) serialize to stable JSON across
/// runs, which keeps golden-regression tests deterministic.
double roundTo(num value, [int places = 3]) {
  var factor = 1;
  for (var i = 0; i < places; i++) {
    factor *= 10;
  }
  return (value * factor).roundToDouble() / factor;
}

/// Serializes a [Stats] to a JSON map with every numeric field rounded via
/// [roundTo] for golden stability.
Map<String, dynamic> statsToJson(Stats stats) => <String, dynamic>{
      'count': stats.count,
      'min': stats.min == null ? null : roundTo(stats.min!),
      'max': stats.max == null ? null : roundTo(stats.max!),
      'avg': stats.avg == null ? null : roundTo(stats.avg!),
      'p50': stats.p50 == null ? null : roundTo(stats.p50!),
      'p95': stats.p95 == null ? null : roundTo(stats.p95!),
      'stddev': stats.stddev == null ? null : roundTo(stats.stddev!),
      'jitter': stats.jitter == null ? null : roundTo(stats.jitter!),
    };
