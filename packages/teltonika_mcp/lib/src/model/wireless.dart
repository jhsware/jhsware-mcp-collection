import 'parsing.dart';

/// A single WiFi radio and its primary SSID.
///
/// TODO(verify): confirm wireless status/config field names (design doc §5.3).
class WirelessRadio {
  /// Creates a [WirelessRadio].
  WirelessRadio({
    this.band,
    this.ssid,
    this.enabled,
    this.channel,
    this.clients,
  });

  /// Parses a radio object.
  factory WirelessRadio.fromJson(Map<String, dynamic> json) {
    return WirelessRadio(
      band: pickString(json, ['band', 'radio', 'hwmode'])?.toLowerCase(),
      ssid: pickString(json, ['ssid', 'name']),
      enabled: pickBool(json, ['enabled', 'up', 'active']),
      channel: pickInt(json, ['channel', 'chan']),
      clients: pickInt(json, ['clients', 'num_assoc', 'assoclist_count']),
    );
  }

  /// Radio band, e.g. "2g" / "5g".
  final String? band;

  /// Primary SSID.
  final String? ssid;

  /// Whether the radio is enabled.
  final bool? enabled;

  /// Active channel.
  final int? channel;

  /// Associated client count.
  final int? clients;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
        'band': band,
        'ssid': ssid,
        'enabled': enabled,
        'channel': channel,
        'clients': clients,
      };
}

/// WiFi status across all radios.
class WirelessStatus {
  /// Creates a [WirelessStatus].
  WirelessStatus({this.radios = const []});

  /// Parses a list of radio objects.
  factory WirelessStatus.fromList(List<dynamic> items) => WirelessStatus(
        radios: items
            .whereType<Map<String, dynamic>>()
            .map(WirelessRadio.fromJson)
            .toList(),
      );

  /// The radios.
  final List<WirelessRadio> radios;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() =>
      {'radios': radios.map((radio) => radio.toJson()).toList()};
}
