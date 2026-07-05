import 'parsing.dart';

/// Modem band/operator selection configuration.
///
/// TODO(verify): confirm band/operator field names on `/modems/{id}/config`
/// (design doc §5.2).
class ModemConfig {
  /// Creates a [ModemConfig].
  ModemConfig({
    this.bandSelection,
    this.lockedBands = const [],
    this.operatorSelection,
    this.operatorCode,
  });

  /// Parses a modem config object.
  factory ModemConfig.fromJson(Map<String, dynamic> json) {
    final bandsRaw = pickRaw(json, ['bands', 'locked_bands', 'band_list']);
    final lockedBands = <String>[];
    if (bandsRaw is List) {
      lockedBands.addAll(bandsRaw.map((e) => e.toString()));
    } else if (bandsRaw is String && bandsRaw.isNotEmpty) {
      lockedBands.addAll(
        bandsRaw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty),
      );
    }
    return ModemConfig(
      bandSelection: pickString(json, [
        'band_selection',
        'band_mode',
        'bandlock',
      ]),
      lockedBands: lockedBands,
      operatorSelection: pickString(json, [
        'operator_selection',
        'operator_mode',
        'net_mode',
      ]),
      operatorCode: pickString(json, ['operator_code', 'operator', 'plmn']),
    );
  }

  /// Band selection mode (e.g. "auto" / "manual").
  final String? bandSelection;

  /// Currently locked LTE bands.
  final List<String> lockedBands;

  /// Operator selection mode (e.g. "auto" / "manual").
  final String? operatorSelection;

  /// Selected operator PLMN code, if manual.
  final String? operatorCode;

  /// A normalized map for tool output.
  Map<String, dynamic> toJson() => {
    'band_selection': bandSelection,
    'locked_bands': lockedBands,
    'operator_selection': operatorSelection,
    'operator_code': operatorCode,
  };
}
