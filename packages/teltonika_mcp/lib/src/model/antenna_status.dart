import '../signal_quality.dart';
import 'parsing.dart';

/// Per-antenna signal view for verifying the external antenna install.
///
/// Reports main/aux RSRP with a balance delta and [SignalQuality] ratings; when
/// the firmware doesn't expose per-antenna fields it falls back to the overall
/// RSRP/SINR so the operation always returns something useful.
///
/// TODO(verify): confirm per-antenna field names (e.g. `rsrp0`/`rsrp1`) on a
/// live TCR100 (design §5.7).
class AntennaStatus {
  /// Creates an [AntennaStatus].
  AntennaStatus({
    this.mainRsrp,
    this.auxRsrp,
    this.overallRsrp,
    this.sinr,
    this.mimo,
    this.carrierAggregation,
  });

  /// Parses a single modem object.
  factory AntennaStatus.fromJson(Map<String, dynamic> json) {
    return AntennaStatus(
      mainRsrp: pickNum(json, [
        'rsrp0',
        'rsrp_0',
        'rsrp_main',
        'main_rsrp',
        'rsrp_ant0',
      ]),
      auxRsrp: pickNum(json, [
        'rsrp1',
        'rsrp_1',
        'rsrp_aux',
        'aux_rsrp',
        'rsrp_ant1',
      ]),
      overallRsrp: pickNum(json, ['rsrp', 'RSRP']),
      sinr: pickNum(json, ['sinr', 'SINR', 'snr']),
      mimo: pickString(json, ['mimo', 'mimo_mode', 'mimo_state']),
      carrierAggregation: pickString(json, [
        'ca',
        'carrier_aggregation',
        'ca_state',
      ]),
    );
  }

  /// Main-antenna RSRP (dBm).
  final num? mainRsrp;

  /// Aux-antenna RSRP (dBm).
  final num? auxRsrp;

  /// Overall RSRP (dBm), used for the fallback view.
  final num? overallRsrp;

  /// Overall SINR (dB), used for the fallback view.
  final num? sinr;

  /// MIMO mode/state, if exposed.
  final String? mimo;

  /// Carrier-aggregation state, if exposed.
  final String? carrierAggregation;

  /// Whether per-antenna RSRP is available.
  bool get hasPerAntenna => mainRsrp != null || auxRsrp != null;

  /// `main − aux` RSRP, when both are present.
  num? get deltaDb =>
      (mainRsrp != null && auxRsrp != null) ? mainRsrp! - auxRsrp! : null;

  /// A normalized map for tool output (per-antenna when available, else a
  /// labelled fallback to the overall metrics).
  Map<String, dynamic> toJson() {
    if (hasPerAntenna) {
      return {
        'per_antenna': true,
        'main': _metric(mainRsrp, SignalQuality.rateRsrp(mainRsrp), 'dBm'),
        'aux': _metric(auxRsrp, SignalQuality.rateRsrp(auxRsrp), 'dBm'),
        'delta_db': deltaDb,
        'balance': _balance(deltaDb),
        'mimo': mimo,
        'carrier_aggregation': carrierAggregation,
      };
    }
    return {
      'per_antenna': false,
      'note':
          'Per-antenna RSRP not exposed by this firmware; '
          'showing overall metrics.',
      'rsrp': _metric(overallRsrp, SignalQuality.rateRsrp(overallRsrp), 'dBm'),
      'sinr': _metric(sinr, SignalQuality.rateSinr(sinr), 'dB'),
      'mimo': mimo,
      'carrier_aggregation': carrierAggregation,
    };
  }

  static Map<String, dynamic> _metric(
    num? value,
    SignalRating rating,
    String unit,
  ) => {'value': value, 'unit': unit, 'rating': rating.name};

  static String? _balance(num? delta) {
    if (delta == null) return null;
    final magnitude = delta.abs();
    if (magnitude <= 3) return 'balanced';
    if (magnitude <= 6) return 'slightly imbalanced';
    return 'imbalanced';
  }
}
