/// A source of wall-clock time and monotonic elapsed time.
///
/// Inject a [Clock] wherever code reads the current time or measures how long
/// something takes, so tests can supply a deterministic implementation (see
/// `FakeClock` in `package:mcp_core/testing.dart`).
///
/// Use [elapsed] — never [now] — to measure durations: [now] (wall clock) can
/// jump backwards or forwards (NTP corrections, DST), whereas [elapsed] is
/// monotonic.
abstract class Clock {
  /// The current wall-clock time.
  DateTime now();

  /// A monotonically non-decreasing duration since an arbitrary, fixed origin.
  ///
  /// Only the difference between two readings is meaningful. Use this — not
  /// [now] — for timing.
  Duration get elapsed;
}

/// The production [Clock]: wall time from [DateTime.now] and a monotonic
/// [elapsed] backed by an internal [Stopwatch].
class SystemClock implements Clock {
  /// Creates a [SystemClock] whose [elapsed] origin is the moment of
  /// construction.
  SystemClock() : _stopwatch = Stopwatch()..start();

  final Stopwatch _stopwatch;

  @override
  DateTime now() => DateTime.now();

  @override
  Duration get elapsed => _stopwatch.elapsed;
}

/// Runs [body] and returns its result together with the [Duration] it took,
/// measured with [clock]'s monotonic [Clock.elapsed] source.
///
/// ```dart
/// final (:value, :elapsed) = await measure(clock, () => fetch(url));
/// ```
Future<({T value, Duration elapsed})> measure<T>(
  Clock clock,
  Future<T> Function() body,
) async {
  final start = clock.elapsed;
  final value = await body();
  return (value: value, elapsed: clock.elapsed - start);
}
