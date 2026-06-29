import 'parsing.dart';

/// Mobile data usage for the current period.
///
/// TODO(verify): confirm data-usage field names and units (bytes vs MB) on the
/// mobile data-usage endpoint (design doc §5.4).
class DataUsage {
  /// Creates a [DataUsage].
  DataUsage({this.sentBytes, this.receivedBytes, this.period, this.sim});

  /// Parses a data-usage object.
  factory DataUsage.fromJson(Map<String, dynamic> json) {
    return DataUsage(
      sentBytes: pickNum(json, ['tx', 'sent', 'tx_bytes', 'upload']),
      receivedBytes: pickNum(json, ['rx', 'received', 'rx_bytes', 'download']),
      period: pickString(json, ['period', 'month']),
      sim: pickString(json, ['sim', 'sim_slot']),
    );
  }

  /// Bytes sent.
  final num? sentBytes;

  /// Bytes received.
  final num? receivedBytes;

  /// Reporting period.
  final String? period;

  /// SIM identifier.
  final String? sim;

  /// Total bytes (sent + received), or null if neither is known.
  num? get totalBytes => (sentBytes == null && receivedBytes == null)
      ? null
      : (sentBytes ?? 0) + (receivedBytes ?? 0);

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
        'sent_bytes': sentBytes,
        'received_bytes': receivedBytes,
        'total_bytes': totalBytes,
        'period': period,
        'sim': sim,
      };
}
