@Tags(['integration'])
library;

import 'dart:convert';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:netquality_mcp/netquality_mcp.dart';
import 'package:netquality_mcp/src/operations/stability.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

Map<String, dynamic> _json(CallToolResult result) =>
    jsonDecode(_text(result)) as Map<String, dynamic>;

/// A latency probe that always reports a healthy fixed RTT.
class _FixedLatency implements LatencyProbe {
  @override
  Future<LatencyResult> probe(String target) async => (
        target: target,
        success: true,
        rtt: const Duration(milliseconds: 25),
        error: null,
      );
}

/// A throughput probe that always times out (download-timeout edge path).
class _TimeoutThroughput implements ThroughputProbe {
  @override
  Future<ThroughputResult> download(int bytes) async => (
        bytes: 0,
        elapsed: const Duration(seconds: 30),
        mbps: 0.0,
        success: false,
        error: 'timeout',
      );

  @override
  Future<ThroughputResult> upload(int bytes) async => download(bytes);
}

const _config = NetQualityConfig(
  latencyTargets: ['t:443'],
  dohResolvers: ['https://doh.test/dns-query'],
  dnsTestDomains: ['example.com'],
  downloadUrl: 'https://speed.test/__down',
  uploadUrl: 'https://speed.test/__up',
);

/// One fake transport wired to every HTTP endpoint the probes use: DoH
/// (NXDOMAIN for `nxdomain.test`), `__down` (N bytes over 80 ms) and `__up`
/// (200 ms). Advances [clock] so timings are deterministic.
FakeHttpClient _transport(FakeClock clock) => FakeHttpClient.handler((request) {
      final url = request.url;
      if (url.path.contains('dns')) {
        clock.advance(const Duration(milliseconds: 10));
        final name = url.queryParameters['name'];
        if (name == 'nxdomain.test') {
          return FakeResponse(200, body: '{"Status":3,"Comment":"NXDOMAIN"}');
        }
        return FakeResponse(200, body: '{"Status":0,"Answer":[{"data":"1.2.3.4"}]}');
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

OperationRouter _router(FakeClock clock, MonitorRegistry registry) =>
    buildNetQualityRouter(
      config: _config,
      clock: clock,
      registry: registry,
      sleep: (d) async => clock.advance(d),
      client: _transport(clock),
      latencyProbe: _FixedLatency(),
    );

void main() {
  group('spot operations (happy path)', () {
    test('latency / dns / download / upload / spot-check', () async {
      final clock = FakeClock();
      final router = _router(clock, MonitorRegistry());

      final latency = _json(await router
          .dispatch({'operation': 'latency', 'samples': 3, 'interval_ms': 0}));
      expect(latency['overall'], 'excellent');
      expect((latency['targets'] as List).single, isA<Map>());

      final dns = _json(await router.dispatch({'operation': 'dns'}));
      expect(dns['success_rate'], 100.0);
      expect(dns['rating'], 'excellent');

      final download = _json(await router
          .dispatch({'operation': 'download', 'bytes': 1000000}));
      expect(download['success'], isTrue);
      expect(download['mbps'], 100.0);

      final upload =
          _json(await router.dispatch({'operation': 'upload', 'bytes': 500000}));
      expect(upload['mbps'], 20.0);

      final spot = _json(await router.dispatch({
        'operation': 'spot-check',
        'samples': 2,
        'interval_ms': 0,
        'download_bytes': 1000000,
        'upload_bytes': 500000,
      }));
      expect(spot['overall'], 'excellent');
      expect((spot['download'] as Map)['mbps'], 100.0);
      expect((spot['upload'] as Map)['mbps'], 20.0);
    });
  });

  group('stability lifecycle (happy path)', () {
    test('start -> status -> stop yields a stable verdict', () async {
      final clock = FakeClock();
      final registry = MonitorRegistry();
      final router = _router(clock, registry);

      final start = _json(await router.dispatch(
        {'operation': 'stability-start', 'interval': '15s', 'duration': '1m'},
      ));
      final id = start['session_id'] as String;
      expect(start['state'], 'running');

      // Poll once while/after it runs, then wait for completion and stop.
      await router
          .dispatch({'operation': 'stability-status', 'session_id': id});
      await registry.get(id)!.done;

      final list = _json(await router.dispatch({'operation': 'stability-list'}));
      expect((list['sessions'] as List), hasLength(1));

      final stop = _json(
        await router.dispatch({'operation': 'stability-stop', 'session_id': id}),
      );
      expect(stop['state'], 'finished');
      expect(stop['verdict'], 'stable');
      expect(stop['incident_count'], 0);
    });
  });

  group('error and edge paths', () {
    test('an unknown operation is actionable', () async {
      final result = await _router(FakeClock(), MonitorRegistry())
          .dispatch({'operation': 'nope'});
      expect(_text(result), contains('Unknown operation'));
    });

    test('an unknown session_id is actionable', () async {
      final result = await _router(FakeClock(), MonitorRegistry())
          .dispatch({'operation': 'stability-status', 'session_id': 'ghost'});
      expect(_text(result), contains('Unknown session'));
    });

    test('a DNS NXDOMAIN is reported as a failure', () async {
      final json = _json(await _router(FakeClock(), MonitorRegistry())
          .dispatch({'operation': 'dns', 'domain': 'nxdomain.test'}));
      expect(json['success_rate'], 0.0);
      expect(json['rating'], 'poor');
      expect((json['queries'] as List).single['success'], isFalse);
    });

    test('a download timeout is reported as a failure', () async {
      final router = buildNetQualityRouter(
        config: _config,
        clock: FakeClock(),
        registry: MonitorRegistry(),
        latencyProbe: _FixedLatency(),
        throughputProbe: _TimeoutThroughput(),
      );
      final json =
          _json(await router.dispatch({'operation': 'download'}));
      expect(json['success'], isFalse);
      expect(json['error'], contains('timeout'));
    });
  });
}
