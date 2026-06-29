/// Qualitative rating for a connectivity-quality metric (design doc §5).
enum QualityRating {
  /// Best tier.
  excellent,

  /// Healthy.
  good,

  /// Marginal — usable but worth improving.
  fair,

  /// Poor — likely to affect the experience.
  poor,

  /// The metric was not available.
  unknown,
}

/// Rates connectivity metrics against the thresholds in the design doc §5.
///
/// Thresholds are approximate and tuned for a metered LTE uplink; at an exact
/// boundary the better rating wins.
abstract final class NetQuality {
  /// Rates average round-trip latency in milliseconds.
  static QualityRating latencyMs(num? ms) {
    if (ms == null) return QualityRating.unknown;
    if (ms <= 30) return QualityRating.excellent;
    if (ms <= 60) return QualityRating.good;
    if (ms <= 120) return QualityRating.fair;
    return QualityRating.poor;
  }

  /// Rates jitter (mean consecutive RTT variation) in milliseconds.
  static QualityRating jitterMs(num? ms) {
    if (ms == null) return QualityRating.unknown;
    if (ms <= 5) return QualityRating.excellent;
    if (ms <= 15) return QualityRating.good;
    if (ms <= 30) return QualityRating.fair;
    return QualityRating.poor;
  }

  /// Rates probe/packet loss as a percentage (0..100).
  static QualityRating lossPercent(num? pct) {
    if (pct == null) return QualityRating.unknown;
    if (pct <= 0) return QualityRating.excellent;
    if (pct <= 1) return QualityRating.good;
    if (pct <= 3) return QualityRating.fair;
    return QualityRating.poor;
  }

  /// Rates DNS resolution time in milliseconds.
  static QualityRating dnsMs(num? ms) {
    if (ms == null) return QualityRating.unknown;
    if (ms <= 30) return QualityRating.excellent;
    if (ms <= 70) return QualityRating.good;
    if (ms <= 150) return QualityRating.fair;
    return QualityRating.poor;
  }

  /// Rates download throughput in megabits per second.
  static QualityRating downloadMbps(num? mbps) {
    if (mbps == null) return QualityRating.unknown;
    if (mbps >= 100) return QualityRating.excellent;
    if (mbps >= 25) return QualityRating.good;
    if (mbps >= 5) return QualityRating.fair;
    return QualityRating.poor;
  }

  /// Rates upload throughput in megabits per second.
  static QualityRating uploadMbps(num? mbps) {
    if (mbps == null) return QualityRating.unknown;
    if (mbps >= 20) return QualityRating.excellent;
    if (mbps >= 5) return QualityRating.good;
    if (mbps >= 1) return QualityRating.fair;
    return QualityRating.poor;
  }

  /// Reduces several ratings to the worst (most severe) known rating.
  ///
  /// [QualityRating.unknown] entries are ignored; when every input is unknown
  /// (or there are none) the result is [QualityRating.unknown].
  static QualityRating worst(Iterable<QualityRating> ratings) {
    const severity = <QualityRating>[
      QualityRating.excellent,
      QualityRating.good,
      QualityRating.fair,
      QualityRating.poor,
    ];
    var worstIndex = -1;
    for (final rating in ratings) {
      final index = severity.indexOf(rating);
      if (index > worstIndex) worstIndex = index;
    }
    return worstIndex < 0 ? QualityRating.unknown : severity[worstIndex];
  }
}
