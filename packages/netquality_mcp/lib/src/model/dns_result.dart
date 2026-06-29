import '../format.dart';
import '../quality.dart';

/// One (resolver, domain) DNS resolution outcome.
class DnsEntry {
  /// Creates a DNS entry.
  DnsEntry({
    required this.resolver,
    required this.domain,
    required this.success,
    required this.ms,
    required this.answers,
    this.error,
  });

  /// The DoH resolver URL queried.
  final String resolver;

  /// The domain that was resolved.
  final String domain;

  /// Whether resolution succeeded (NOERROR with at least one answer).
  final bool success;

  /// Resolution time in milliseconds, or `null` on failure.
  final double? ms;

  /// Number of answer records, or `null` on failure.
  final int? answers;

  /// A short failure reason, when [success] is `false`.
  final String? error;

  /// A stable JSON view.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'resolver': resolver,
        'domain': domain,
        'success': success,
        'ms': ms == null ? null : roundTo(ms!),
        'answers': answers,
        'error': error,
      };
}

/// Aggregated DNS metrics produced by the `dns` operation.
class DnsSummary {
  /// Creates a DNS summary over [entries].
  DnsSummary(this.entries);

  /// Every (resolver, domain) outcome, in query order.
  final List<DnsEntry> entries;

  /// Percentage of queries that succeeded (0..100).
  double get successRate =>
      entries.isEmpty ? 0 : entries.where((e) => e.success).length / entries.length * 100;

  /// Mean resolution time of the successful queries, or `null` when none
  /// succeeded.
  double? get avgMs {
    final times = entries
        .where((e) => e.success && e.ms != null)
        .map((e) => e.ms!)
        .toList(growable: false);
    if (times.isEmpty) return null;
    return times.reduce((a, b) => a + b) / times.length;
  }

  /// The overall rating: the worst of average resolution time and failure rate.
  QualityRating get rating => NetQuality.worst(<QualityRating>[
        NetQuality.dnsMs(avgMs),
        NetQuality.lossPercent(100 - successRate),
      ]);

  /// A stable JSON view.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'queries': entries.map((e) => e.toJson()).toList(),
        'success_rate': roundTo(successRate),
        'avg_ms': avgMs == null ? null : roundTo(avgMs!),
        'rating': rating.name,
      };
}
