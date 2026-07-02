/// The kind of connectivity incident detected by the stability monitor.
enum IncidentType {
  /// One or more consecutive probe losses (the link dropped).
  lossSpike,

  /// Latency exceeded the spike ceiling or the rolling baseline.
  latencySpike,

  /// A DNS resolution failed.
  dnsFailure,

  /// Throughput fell below the floor (only when throughput sampling is on).
  throughputDrop,

  /// A probe threw an unexpected error during a tick (defensive: the monitor
  /// records it and continues rather than crashing).
  probeError,
}

/// The stable wire name for [type] (used in JSON output and goldens).
String incidentTypeName(IncidentType type) => switch (type) {
      IncidentType.lossSpike => 'loss-spike',
      IncidentType.latencySpike => 'latency-spike',
      IncidentType.dnsFailure => 'dns-failure',
      IncidentType.throughputDrop => 'throughput-drop',
      IncidentType.probeError => 'probe-error',
    };

/// A detected connectivity incident spanning one or more consecutive bad ticks.
///
/// An incident opens on the first bad tick of its [type] and closes on the
/// first subsequent good tick (or when the session finishes). [endedAt] is
/// `null` while the incident is still [ongoing]; [severity] counts the bad
/// ticks observed while it was open.
class Incident {
  /// Opens an incident.
  Incident({
    required this.id,
    required this.type,
    required this.startedAt,
    this.detail,
    this.severity = 1,
    this.endedAt,
  });

  /// Monotonic id within a session (also the status cursor key).
  final int id;

  /// The incident kind.
  final IncidentType type;

  /// When the incident opened.
  final DateTime startedAt;

  /// When the incident closed, or `null` while still ongoing.
  DateTime? endedAt;

  /// Number of bad ticks observed while the incident was open.
  int severity;

  /// A short human-readable detail (e.g. the peak metric or error).
  final String? detail;

  /// Whether the incident is still open.
  bool get ongoing => endedAt == null;

  /// A stable JSON view.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': incidentTypeName(type),
        'started_at': startedAt.toIso8601String(),
        'ended_at': endedAt?.toIso8601String(),
        'ongoing': ongoing,
        'severity': severity,
        'detail': detail,
      };
}
