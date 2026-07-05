import 'parsing.dart';

/// WAN / uplink delivery status — the read-back for `set-connection-mode` and
/// `reboot`. Complements `failover-status` (which focuses on mwan state).
///
/// TODO(verify): confirm `/interfaces/status` (or `/internet/status`) field
/// names on a live TCR100 (design §5.7).
class UplinkStatus {
  /// Creates an [UplinkStatus].
  UplinkStatus({
    this.interface,
    this.connectionState,
    this.wanIp,
    this.gateway,
    this.dns,
    this.uptimeSeconds,
    this.defaultRoute,
    this.rxBytes,
    this.txBytes,
  });

  /// Parses an uplink/interface status object.
  factory UplinkStatus.fromJson(Map<String, dynamic> json) {
    return UplinkStatus(
      interface: pickString(json, [
        'interface',
        'ifname',
        'l3_device',
        'device',
        'uplink',
        'name',
      ]),
      connectionState: _connectionState(json),
      wanIp: pickString(json, ['wan_ip', 'ipaddr', 'ip', 'ipv4', 'address']),
      gateway: pickString(json, ['gateway', 'gw', 'nexthop']),
      dns: _dns(json),
      uptimeSeconds: pickInt(json, ['uptime', 'connection_uptime']),
      defaultRoute: pickString(json, [
        'default_route',
        'defaultroute',
        'route',
      ]),
      rxBytes: pickInt(json, ['rx_bytes', 'rx', 'rx_bytes_total']),
      txBytes: pickInt(json, ['tx_bytes', 'tx', 'tx_bytes_total']),
    );
  }

  /// Active uplink interface name.
  final String? interface;

  /// Uplink connection state.
  final String? connectionState;

  /// Assigned WAN IP.
  final String? wanIp;

  /// Default gateway.
  final String? gateway;

  /// DNS servers.
  final List<String>? dns;

  /// Connection uptime in seconds.
  final int? uptimeSeconds;

  /// The current default-route interface.
  final String? defaultRoute;

  /// Received bytes counter, if available.
  final int? rxBytes;

  /// Transmitted bytes counter, if available.
  final int? txBytes;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
    'interface': interface,
    'connection_state': connectionState,
    'wan_ip': wanIp,
    'gateway': gateway,
    'dns': dns,
    'uptime_seconds': uptimeSeconds,
    'default_route': defaultRoute,
    'counters': {'rx_bytes': rxBytes, 'tx_bytes': txBytes},
  };

  static String? _connectionState(Map<String, dynamic> json) {
    final explicit = pickString(json, [
      'status',
      'state',
      'connection_state',
      'conn_state',
    ]);
    if (explicit != null) return explicit;
    final up = pickBool(json, ['up', 'connected', 'online']);
    if (up != null) return up ? 'up' : 'down';
    return null;
  }

  static List<String>? _dns(Map<String, dynamic> json) {
    final raw = pickRaw(json, ['dns', 'dns_servers', 'nameservers']);
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return raw
          .split(RegExp(r'[\s,]+'))
          .where((part) => part.isNotEmpty)
          .toList();
    }
    return null;
  }
}
