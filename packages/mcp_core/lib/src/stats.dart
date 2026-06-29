import 'dart:math' as math;

/// An immutable numeric summary produced by [summarize].
///
/// [count] is always present. Every aggregate field is `null` for an empty
/// input (see [Stats.empty]); this mirrors how the workspace's existing
/// `signal-sample` summary treats an empty series — it never throws.
class Stats {
  /// Creates a [Stats] from explicit values.
  ///
  /// Prefer [summarize] for real data, or [Stats.empty] for the empty case.
  const Stats({
    required this.count,
    this.min,
    this.max,
    this.avg,
    this.p50,
    this.p95,
    this.stddev,
    this.jitter,
  });

  /// An empty summary: [count] is `0` and every aggregate is `null`.
  const Stats.empty()
      : count = 0,
        min = null,
        max = null,
        avg = null,
        p50 = null,
        p95 = null,
        stddev = null,
        jitter = null;

  /// The number of samples summarised.
  final int count;

  /// The smallest sample, or `null` when [count] is `0`.
  final num? min;

  /// The largest sample, or `null` when [count] is `0`.
  final num? max;

  /// The arithmetic mean of the samples, or `null` when [count] is `0`.
  final double? avg;

  /// The 50th percentile (median) by the nearest-rank method, or `null` when
  /// [count] is `0`. See [summarize] for the exact definition.
  final num? p50;

  /// The 95th percentile by the nearest-rank method, or `null` when [count] is
  /// `0`. See [summarize] for the exact definition.
  final num? p95;

  /// The population standard deviation (divisor `N`), or `null` when [count] is
  /// `0`. A single sample yields `0`.
  final double? stddev;

  /// The mean absolute difference between consecutive samples, in input order,
  /// or `null` when fewer than two samples are present.
  final double? jitter;

  /// A JSON-friendly view of this summary.
  ///
  /// All keys are always present; values are `null` when undefined.
  Map<String, dynamic> toJson() => {
        'count': count,
        'min': min,
        'max': max,
        'avg': avg,
        'p50': p50,
        'p95': p95,
        'stddev': stddev,
        'jitter': jitter,
      };

  @override
  String toString() => 'Stats(${toJson()})';
}

/// Summarises [values] into a [Stats].
///
/// Computes [Stats.count], [Stats.min], [Stats.max], [Stats.avg] (arithmetic
/// mean), [Stats.stddev] (population standard deviation, divisor `N`),
/// [Stats.jitter] (the mean of `|values[i] - values[i - 1]|` over consecutive
/// samples **in input order**; `null` for fewer than two samples), and the
/// [Stats.p50]/[Stats.p95] percentiles.
///
/// Percentiles use the **nearest-rank** method on an ascending sorted copy:
/// for a percentile `p` (0–100) over `n` samples the rank is
/// `ceil(p / 100 * n)`, clamped to `1..n`, and the result is the sample at that
/// 1-based rank. For example the median of `[10, 20, 30]` is `20` and its p95
/// is `30`.
///
/// An empty [values] returns [Stats.empty] and never throws.
Stats summarize(Iterable<num> values) {
  final list = values.toList(growable: false);
  if (list.isEmpty) return const Stats.empty();

  num min = list.first;
  num max = list.first;
  var sum = 0.0;
  var jitterSum = 0.0;
  num? prev;
  for (final value in list) {
    if (value < min) min = value;
    if (value > max) max = value;
    sum += value;
    if (prev != null) jitterSum += (value - prev).abs();
    prev = value;
  }

  final count = list.length;
  final avg = sum / count;

  var sqDiff = 0.0;
  for (final value in list) {
    final d = value - avg;
    sqDiff += d * d;
  }
  final stddev = math.sqrt(sqDiff / count);

  final sorted = [...list]..sort();

  return Stats(
    count: count,
    min: min,
    max: max,
    avg: avg,
    p50: _nearestRank(sorted, 50),
    p95: _nearestRank(sorted, 95),
    stddev: stddev,
    jitter: count < 2 ? null : jitterSum / (count - 1),
  );
}

/// Returns the [p]th percentile (0–100) of [sorted] using the nearest-rank
/// method. [sorted] must be non-empty and sorted ascending.
num _nearestRank(List<num> sorted, num p) {
  final n = sorted.length;
  var rank = (p / 100 * n).ceil();
  if (rank < 1) rank = 1;
  if (rank > n) rank = n;
  return sorted[rank - 1];
}
