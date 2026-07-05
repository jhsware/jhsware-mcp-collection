import 'parsing.dart';

/// Uplink / failover (mwan) status.
///
/// Sourced from the confirmed `GET /failover/status`. Field names are parsed
/// tolerantly across firmwares.
class FailoverStatus {
  /// Creates a [FailoverStatus].
  FailoverStatus({this.state, this.uptimeSeconds, this.defaultRoute});

  /// Parses a failover-status object.
  factory FailoverStatus.fromJson(Map<String, dynamic> json) {
    return FailoverStatus(
      state: pickString(json, ['status', 'state', 'online']),
      uptimeSeconds: pickInt(json, ['uptime', 'connection_uptime']),
      defaultRoute: pickString(json, ['interface', 'default_route', 'route']),
    );
  }

  /// Uplink/failover state.
  final String? state;

  /// Connection uptime in seconds.
  final int? uptimeSeconds;

  /// The current default-route interface.
  final String? defaultRoute;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
    'state': state,
    'uptime_seconds': uptimeSeconds,
    'default_route': defaultRoute,
  };
}
