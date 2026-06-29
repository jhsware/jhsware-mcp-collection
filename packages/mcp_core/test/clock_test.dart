import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:test/test.dart';

void main() {
  group('FakeClock', () {
    test('advance moves now() and elapsed by the same duration', () {
      final start = DateTime(2026, 1, 1, 12);
      final clock = FakeClock(start: start);
      expect(clock.now(), start);
      expect(clock.elapsed, Duration.zero);

      clock.advance(const Duration(seconds: 5));
      expect(clock.now(), start.add(const Duration(seconds: 5)));
      expect(clock.elapsed, const Duration(seconds: 5));

      clock.advance(const Duration(seconds: 3));
      expect(clock.now(), start.add(const Duration(seconds: 8)));
      expect(clock.elapsed, const Duration(seconds: 8));
    });

    test('setNow changes wall time without touching elapsed', () {
      final clock = FakeClock(start: DateTime(2026));
      clock.advance(const Duration(seconds: 1));
      final t = DateTime(2030, 6, 1);
      clock.setNow(t);
      expect(clock.now(), t);
      expect(clock.elapsed, const Duration(seconds: 1));
    });

    test('advance rejects negative durations', () {
      final clock = FakeClock();
      expect(
        () => clock.advance(const Duration(seconds: -1)),
        throwsArgumentError,
      );
    });

    test('defaults to DateTime(2000) and zero elapsed', () {
      final clock = FakeClock();
      expect(clock.now(), DateTime(2000));
      expect(clock.elapsed, Duration.zero);
    });
  });

  group('measure', () {
    test(
      'returns the body result and the elapsed measured by the clock',
      () async {
        final clock = FakeClock();
        final result = await measure(clock, () async {
          clock.advance(const Duration(milliseconds: 250));
          return 'ok';
        });
        expect(result.value, 'ok');
        expect(result.elapsed, const Duration(milliseconds: 250));
      },
    );

    test('elapsed is zero when no time is advanced', () async {
      final clock = FakeClock();
      final result = await measure(clock, () async => 7);
      expect(result.value, 7);
      expect(result.elapsed, Duration.zero);
    });
  });
}
