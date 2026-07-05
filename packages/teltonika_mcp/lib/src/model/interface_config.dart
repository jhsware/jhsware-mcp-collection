import 'parsing.dart';

/// Mobile interface connection-mode configuration.
///
/// Distinguishes NAT / Bridge / Passthrough and, for passthrough/bridge, the
/// target MAC that receives the public IP (design doc §2.1, §5.3).
///
/// TODO(verify): confirm mode/mac field names on `/interfaces/config`.
class InterfaceConfig {
  /// Creates an [InterfaceConfig].
  InterfaceConfig({this.mode, this.passthroughMac});

  /// Parses an interface config object.
  factory InterfaceConfig.fromJson(Map<String, dynamic> json) {
    return InterfaceConfig(
      mode: pickString(json, [
        'mode',
        'method',
        'mobile_mode',
        'conn_mode',
      ])?.toLowerCase(),
      passthroughMac: pickString(json, [
        'mac',
        'passthrough_mac',
        'dhcp_mac',
        'target_mac',
      ]),
    );
  }

  /// Connection mode: "nat", "bridge" or "passthrough".
  final String? mode;

  /// Target MAC receiving the public IP (passthrough/bridge), if set.
  final String? passthroughMac;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
    'mode': mode,
    'passthrough_mac': passthroughMac,
  };
}
