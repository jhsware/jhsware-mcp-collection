import 'dart:math' as math;

import 'package:mcp_core/mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('summarize', () {
    test('empty input returns Stats.empty and never throws', () {
      final s = summarize(const <num>[]);
      expect(s.count, 0);
      expect(s.min, isNull);
      expect(s.max, isNull);
      expect(s.avg, isNull);
      expect(s.p50, isNull);
      expect(s.p95, isNull);
      expect(s.stddev, isNull);
      expect(s.jitter, isNull);
      expect(s.toJson(), const Stats.empty().toJson());
    });

    test('single element: stddev is 0 and jitter is null', () {
      final s = summarize(const [42]);
      expect(s.count, 1);
      expect(s.min, 42);
      expect(s.max, 42);
      expect(s.avg, 42.0);
      expect(s.p50, 42);
      expect(s.p95, 42);
      expect(s.stddev, 0);
      expect(s.jitter, isNull);
    });

    test('known vector [10, 20, 30]', () {
      final s = summarize(const [10, 20, 30]);
      expect(s.count, 3);
      expect(s.min, 10);
      expect(s.max, 30);
      expect(s.avg, 20.0);
      expect(s.p50, 20);
      expect(s.p95, 30);
      // population stddev = sqrt(((10-20)^2 + 0 + (30-20)^2) / 3) = sqrt(200/3)
      expect(s.stddev, closeTo(math.sqrt(200 / 3), 1e-12));
      // jitter = mean(|20-10|, |30-20|) = 10
      expect(s.jitter, closeTo(10, 1e-12));
    });

    test('p50/p95 use nearest-rank over 1..20', () {
      final s = summarize(List<int>.generate(20, (i) => i + 1));
      expect(s.min, 1);
      expect(s.max, 20);
      // p50: rank = ceil(0.50 * 20) = 10 -> value 10
      expect(s.p50, 10);
      // p95: rank = ceil(0.95 * 20) = 19 -> value 19
      expect(s.p95, 19);
    });

    test('jitter follows input order, percentiles follow sorted order', () {
      final s = summarize(const [10, 0, 10]);
      // diffs |0-10| + |10-0| = 20, /2 = 10
      expect(s.jitter, closeTo(10, 1e-12));
      // sorted [0, 10, 10]: p50 rank = ceil(1.5) = 2 -> 10
      expect(s.p50, 10);
      expect(s.min, 0);
      expect(s.max, 10);
    });

    test('toJson round-trips all fields', () {
      final json = summarize(const [1, 2]).toJson();
      expect(
        json.keys,
        containsAll(<String>[
          'count',
          'min',
          'max',
          'avg',
          'p50',
          'p95',
          'stddev',
          'jitter',
        ]),
      );
      expect(json['count'], 2);
      expect(json['min'], 1);
      expect(json['max'], 2);
      expect(json['avg'], 1.5);
      expect(json['jitter'], closeTo(1, 1e-12));
    });
  });
}
