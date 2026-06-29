/// Lifecycle state of a stability-monitor session.
enum SessionState {
  /// The probe loop is still running.
  running,

  /// The loop has stopped (duration reached or explicitly stopped).
  finished,
}

/// An immutable configuration snapshot for a monitor session.
///
/// [target]/[resolver]/[domain] are the resolved values the loop probes (an
/// override or the first configured default). Retention caps ([maxSamples],
/// [maxIncidents]) bound memory; latency percentiles in a report are computed
/// over the retained sample window.
class MonitorConfig {
  /// Creates a config snapshot.
  MonitorConfig({
    required this.interval,
    required this.probes,
    required this.includeThroughput,
    required this.throughputEvery,
    required this.target,
    required this.resolver,
    required this.domain,
    this.duration,
    this.label,
    this.maxSamples = 600,
    this.maxIncidents = 100,
  });

  /// Probe cadence.
  final Duration interval;

  /// Total run time, or `null` to run until stopped.
  final Duration? duration;

  /// Enabled light probes (subset of `{latency, dns}`).
  final Set<String> probes;

  /// Whether to also sample throughput (consumes data).
  final bool includeThroughput;

  /// Cadence of throughput samples when [includeThroughput] is set.
  final Duration throughputEvery;

  /// Resolved latency `host:port` target.
  final String target;

  /// Resolved DoH resolver URL.
  final String resolver;

  /// Resolved domain to resolve.
  final String domain;

  /// Optional caller-supplied label.
  final String? label;

  /// Maximum retained latency samples (older ones are dropped).
  final int maxSamples;

  /// Maximum retained incidents.
  final int maxIncidents;

  /// The caller-facing config echo.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'interval_seconds': interval.inSeconds,
        'duration_seconds': duration?.inSeconds,
        'probes': probes.toList(),
        'include_throughput': includeThroughput,
        'throughput_every_seconds':
            includeThroughput ? throughputEvery.inSeconds : null,
        'target': target,
        'resolver': resolver,
        'domain': domain,
        'label': label,
      };
}
