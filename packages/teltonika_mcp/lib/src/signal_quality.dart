/// Qualitative rating for an LTE signal metric (design doc §6).
enum SignalRating {
  /// Strong signal.
  excellent,

  /// Usable, healthy signal.
  good,

  /// Marginal — worth improving the antenna aim.
  fair,

  /// Weak — likely unstable.
  poor,

  /// The metric was not available.
  unknown,
}

/// Rates LTE signal metrics against the thresholds in the design doc §6.
///
/// Boundaries follow common LTE guidance and Teltonika's *Mobile Signal
/// Strength Recommendations* and are approximate; at an exact boundary the
/// higher rating wins.
abstract final class SignalQuality {
  /// Rates RSRP (reference signal received power) in dBm.
  static SignalRating rateRsrp(num? dbm) {
    if (dbm == null) return SignalRating.unknown;
    if (dbm >= -90) return SignalRating.excellent;
    if (dbm >= -105) return SignalRating.good;
    if (dbm >= -115) return SignalRating.fair;
    return SignalRating.poor;
  }

  /// Rates RSRQ (reference signal received quality) in dB.
  static SignalRating rateRsrq(num? db) {
    if (db == null) return SignalRating.unknown;
    if (db >= -10) return SignalRating.excellent;
    if (db >= -15) return SignalRating.good;
    if (db >= -20) return SignalRating.fair;
    return SignalRating.poor;
  }

  /// Rates SINR (signal to interference + noise ratio) in dB.
  static SignalRating rateSinr(num? db) {
    if (db == null) return SignalRating.unknown;
    if (db >= 20) return SignalRating.excellent;
    if (db >= 13) return SignalRating.good;
    if (db >= 0) return SignalRating.fair;
    return SignalRating.poor;
  }

  /// Rates RSSI (received signal strength indicator) in dBm.
  static SignalRating rateRssi(num? dbm) {
    if (dbm == null) return SignalRating.unknown;
    if (dbm >= -65) return SignalRating.excellent;
    if (dbm >= -75) return SignalRating.good;
    if (dbm >= -85) return SignalRating.fair;
    return SignalRating.poor;
  }
}
