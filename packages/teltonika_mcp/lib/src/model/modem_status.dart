import '../signal_quality.dart';
import 'parsing.dart';

/// Live LTE modem status: signal metrics plus network identity.
///
/// TODO(verify): confirm field names against a live TCR100 `/modems/status`
/// payload for the installed firmware (design doc §5.1).
class ModemStatus {
  /// Creates a [ModemStatus].
  ModemStatus({
    this.modemId,
    this.rsrp,
    this.rsrq,
    this.sinr,
    this.rssi,
    this.networkType,
    this.operatorName,
    this.operatorState,
    this.connectionState,
    this.band,
    this.cellId,
  });

  /// Parses a single modem object.
  factory ModemStatus.fromJson(Map<String, dynamic> json) {
    return ModemStatus(
      modemId: pickString(json, ['id', 'modem', 'modem_id']),
      rsrp: pickNum(json, ['rsrp', 'RSRP']),
      rsrq: pickNum(json, ['rsrq', 'RSRQ']),
      sinr: pickNum(json, ['sinr', 'SINR', 'snr']),
      rssi: pickNum(json, ['rssi', 'RSSI', 'signal']),
      networkType:
          pickString(json, ['conntype', 'network_type', 'nettype', 'service']),
      operatorName: pickString(json, ['operator', 'opname', 'network']),
      operatorState: pickString(json, ['opstate', 'operator_state', 'reg']),
      connectionState:
          pickString(json, ['connstate', 'connection_state', 'state']),
      band: pickString(json, ['band', 'lte_band', 'current_band']),
      cellId: pickString(json, ['cellid', 'cell_id', 'cell']),
    );
  }

  /// Optional modem identifier.
  final String? modemId;

  /// Reference signal received power, dBm.
  final num? rsrp;

  /// Reference signal received quality, dB.
  final num? rsrq;

  /// Signal-to-interference-plus-noise ratio, dB.
  final num? sinr;

  /// Total received signal strength, dBm.
  final num? rssi;

  /// Network type (e.g. "4G (LTE)").
  final String? networkType;

  /// Operator / network name.
  final String? operatorName;

  /// Operator registration state.
  final String? operatorState;

  /// Mobile connection state.
  final String? connectionState;

  /// Active LTE band.
  final String? band;

  /// Serving cell identifier.
  final String? cellId;

  /// RSRP quality rating.
  SignalRating get rsrpRating => SignalQuality.rateRsrp(rsrp);

  /// RSRQ quality rating.
  SignalRating get rsrqRating => SignalQuality.rateRsrq(rsrq);

  /// SINR quality rating.
  SignalRating get sinrRating => SignalQuality.rateSinr(sinr);

  /// RSSI quality rating.
  SignalRating get rssiRating => SignalQuality.rateRssi(rssi);

  /// A normalized map for tool output (signal metrics carry value/unit/rating).
  Map<String, dynamic> toJson() => {
        if (modemId != null) 'modem_id': modemId,
        'signal': {
          'rsrp': _metric(rsrp, rsrpRating, 'dBm'),
          'rsrq': _metric(rsrq, rsrqRating, 'dB'),
          'sinr': _metric(sinr, sinrRating, 'dB'),
          'rssi': _metric(rssi, rssiRating, 'dBm'),
        },
        'network': {
          'type': networkType,
          'operator': operatorName,
          'operator_state': operatorState,
          'connection_state': connectionState,
          'band': band,
          'cell_id': cellId,
        },
      };

  static Map<String, dynamic> _metric(
    num? value,
    SignalRating rating,
    String unit,
  ) =>
      {'value': value, 'unit': unit, 'rating': rating.name};
}
