import '../quality.dart';
import 'dns_result.dart';
import 'latency_result.dart';
import 'throughput_result.dart';

/// A consolidated spot-check report aggregating each section and an overall
/// verdict.
class SpotReport {
  /// Creates a spot report. [download]/[upload] are `null` when throughput was
  /// skipped.
  SpotReport({
    required this.latency,
    required this.dns,
    this.download,
    this.upload,
  });

  /// Latency section (probed against the first configured target).
  final LatencySummary latency;

  /// DNS section.
  final DnsSummary dns;

  /// Download section, or `null` when skipped.
  final ThroughputSummary? download;

  /// Upload section, or `null` when skipped.
  final ThroughputSummary? upload;

  /// The overall verdict: the worst of the present sections.
  QualityRating get overall => NetQuality.worst(<QualityRating>[
        latency.rating,
        dns.rating,
        if (download != null) download!.rating,
        if (upload != null) upload!.rating,
      ]);

  /// A stable JSON view.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'overall': overall.name,
        'latency': latency.toJson(),
        'dns': dns.toJson(),
        'download': download?.toJson(),
        'upload': upload?.toJson(),
      };
}
