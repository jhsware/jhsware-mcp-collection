import '../clock.dart';

/// A deterministic [Clock] for tests.
///
/// Both the wall-clock [now] and the monotonic [elapsed] start at a fixed
/// point and only move when [advance] is called (or when the wall time is set
/// via [setNow]), so time-dependent code can be driven step by step without
/// real delays.
///
/// This is test scaffolding: it is exported only from
/// `package:mcp_core/testing.dart` and must never be used by production code.
class FakeClock implements Clock {
  /// Creates a clock whose wall time starts at [start] (default
  /// `DateTime(2000)`) and whose [elapsed] starts at [Duration.zero].
  FakeClock({DateTime? start}) : _now = start ?? DateTime(2000);

  DateTime _now;
  Duration _elapsed = Duration.zero;

  @override
  DateTime now() => _now;

  /// Sets the wall-clock time returned by [now] without changing [elapsed].
  ///
  /// `now` is a method on [Clock], so the wall time is set through this method
  /// rather than an assignable property.
  void setNow(DateTime value) => _now = value;

  @override
  Duration get elapsed => _elapsed;

  /// Advances both [now] and [elapsed] by [d], keeping them consistent.
  ///
  /// [d] must not be negative (the monotonic source never moves backwards).
  void advance(Duration d) {
    if (d.isNegative) {
      throw ArgumentError.value(d, 'd', 'must not be negative');
    }
    _now = _now.add(d);
    _elapsed += d;
  }
}
