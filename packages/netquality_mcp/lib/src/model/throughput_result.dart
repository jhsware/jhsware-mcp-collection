import '../format.dart';
import '../quality.dart';

/// Throughput metrics produced by the `download` / `upload` operations.
class ThroughputSummary {
  /// Creates a throughput summary.
  ThroughputSummary({
    required this.direction,
    required this.bytes,
    required this.elapsedMs,
    required this.mbps,
    required this.success,
    this.error,
  });

  /// `'download'` or `'upload'`.
  final String direction;

  /// Bytes transferred.
  final int bytes;

  /// Transfer time in milliseconds.
  final double elapsedMs;

  /// Achieved throughput in megabits per second.
  final double mbps;

  /// Whether the transfer completed.
  final bool success;

  /// A short failure reason, when [success] is `false`.
  final String? error;

  /// A reminder that this probe moves real data (relevant on metered links).
  static const String dataUsageNote =
      'This probe transfers real data; mind metered or capped connections.';

  /// The throughput rating for this [direction] (`unknown` on failure).
  QualityRating get rating {
    final value = success ? mbps : null;
    return direction == 'upload'
        ? NetQuality.uploadMbps(value)
        : NetQuality.downloadMbps(value);
  }

  /// A stable JSON view (numbers rounded for golden tests).
  Map<String, dynamic> toJson() => <String, dynamic>{
        'direction': direction,
        'bytes': bytes,
        'elapsed_ms': roundTo(elapsedMs),
        'mbps': roundTo(mbps),
        'success': success,
        'error': error,
        'rating': rating.name,
        'data_usage_note': dataUsageNote,
      };
}
