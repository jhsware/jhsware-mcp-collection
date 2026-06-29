import 'parsing.dart';

/// Uplink / failover (mwan) status.
///
/// TODO(verify): confirm `/internet/status` or mwan field names (design §5.4).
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
