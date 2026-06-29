import 'dart:convert';

import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:netquality_mcp/netquality_mcp.dart';
import 'package:test/test.dart';

Map<String, dynamic> _json(CallToolResult result) =>
    jsonDecode((result.content.first as TextContent).text)
        as Map<String, dynamic>;

/// A scripted latency probe: succeeds with [rtt], failing every [failEvery]th
/// probe (`0` = never fails).
class _FakeLatencyProbe implements LatencyProbe {
  _FakeLatencyProbe(this.rtt, {this.failEvery = 0});

  final Duration rtt;
  final int failEvery;
  int _count = 0;

  @override
  Future<LatencyResult> probe(String target) async {
    _count++;
    if (failEvery > 0 && _count % failEvery == 0) {
      return (target: target, success: false, rtt: null, error: 'loss');
    }
    return (target: target, success: true, rtt: rtt, error: null);
  }
}

const _config = NetQualityConfig(
  latencyTargets: ['t:443'],
  dohResolvers: ['https://doh.test/dns-query'],
  dnsTestDomains: ['example.com'],
  downloadUrl: 'https://speed.test/__down',
  uploadUrl: 'https://speed.test/__up',
);

FakeHttpClient _httpFake(FakeClock clock) => FakeHttpClient.handler((request) {
      final url = request.url;
      if (url.path.contains('dns')) {
        clock.advance(const Duration(milliseconds: 10));
        return FakeResponse(200,
            body: '{"Status":0,"Answer":[{"data":"1.2.3.4"}]}');
      }
      if (url.path.contains('__down')) {
        clock.advance(const Duration(milliseconds: 80));
        return FakeResponse(200,
            body: 'a' * int.parse(url.queryParameters['bytes']!));
      }
      if (url.path.contains('__up')) {
        clock.advance(const Duration(milliseconds: 200));
        return FakeResponse(200, body: 'ok');
      }
      return FakeResponse(404, body: 'unexpected $url');
    });

void main() {
  group('latency operation', () {
    test('summarises RTTs and reports zero loss on success', () async {
      final clock = FakeClock();
      final router = buildNetQualityRouter(
        config: _config,
        clock: clock,
        client: _httpFake(clock),
        latencyProbe: _FakeLatencyProbe(const Duration(milliseconds: 20)),
      );
      final json = _json(await router
          .dispatch({'operation': 'latency', 'samples': 4, 'interval_ms': 0}));
      final target = (json['targets'] as List).first as Map<String, dynamic>;
      expect(target['samples'], 4);
      expect(target['loss_percent'], 0.0);
      expect((target['stats'] as Map)['avg'], 20.0);
      expect(target['rating'], 'excellent');
    });

    test('computes loss when some probes fail', () async {
      final clock = FakeClock();
      final router = buildNetQualityRouter(
        config: _config,
        clock: clock,
        client: _httpFake(clock),
        latencyProbe:
            _FakeLatencyProbe(const Duration(milliseconds: 20), failEvery: 2),
      );
      final json = _json(await router
          .dispatch({'operation': 'latency', 'samples': 4, 'interval_ms': 0}));
      final target = (json['targets'] as List).first as Map<String, dynamic>;
      expect(target['loss_percent'], 50.0); // 2 of 4 fail
      expect(target['rating'], 'poor');
    });
  });

  group('spot-check operation', () {
    test('skip_speed omits download and upload', () async {
      final clock = FakeClock();
      final router = buildNetQualityRouter(
        config: _config,
        clock: clock,
        client: _httpFake(clock),
        latencyProbe: _FakeLatencyProbe(const Duration(milliseconds: 20)),
      );
      final json = _json(await router.dispatch({
        'operation': 'spot-check',
        'samples': 2,
        'interval_ms': 0,
        'skip_speed': true,
      }));
      expect(json['download'], isNull);
      expect(json['upload'], isNull);
      expect(json['latency'], isNotNull);
      expect(json['dns'], isNotNull);
      expect(json['overall'], 'excellent');
    });

    test('includes throughput by default with the expected Mbps', () async {
      final clock = FakeClock();
      final router = buildNetQualityRouter(
        config: _config,
        clock: clock,
        client: _httpFake(clock),
        latencyProbe: _FakeLatencyProbe(const Duration(milliseconds: 20)),
      );
      final json = _json(await router.dispatch({
        'operation': 'spot-check',
        'samples': 2,
        'interval_ms': 0,
        'download_bytes': 1000000,
        'upload_bytes': 500000,
      }));
      expect((json['download'] as Map)['mbps'], 100.0);
      expect((json['upload'] as Map)['mbps'], 20.0);
      expect(json['overall'], 'excellent');
    });
  });

  group('download operation', () {
    test('clamps an over-large byte size to the maximum', () async {
      final clock = FakeClock();
      final client = FakeHttpClient.handler((_) {
        clock.advance(const Duration(milliseconds: 1));
        return FakeResponse(200, body: '');
      });
      final router = buildNetQualityRouter(
        config: _config,
        clock: clock,
        client: client,
        latencyProbe: _FakeLatencyProbe(const Duration(milliseconds: 20)),
      );
      await router.dispatch({'operation': 'download', 'bytes': 999999999999});
      expect(client.requests.last.url.queryParameters['bytes'], '100000000');
    });
  });
}
