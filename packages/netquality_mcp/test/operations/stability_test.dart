import 'dart:async';
import 'dart:convert';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:netquality_mcp/netquality_mcp.dart';
import 'package:netquality_mcp/src/model/monitor_session.dart';
import 'package:netquality_mcp/src/operations/spot.dart';
import 'package:netquality_mcp/src/operations/stability.dart';
import 'package:test/test.dart';

Map<String, dynamic> _json(CallToolResult result) =>
    jsonDecode((result.content.first as TextContent).text)
        as Map<String, dynamic>;

/// Latency probe scripted per tick: `null` = loss, else a fixed RTT. Ticks
/// beyond the script are a healthy 20 ms.
class _ScriptedLatency implements LatencyProbe {
  _ScriptedLatency(this.rtts);
  final List<Duration?> rtts;
  int _i = 0;

  @override
  Future<LatencyResult> probe(String target) async {
    final rtt = _i < rtts.length ? rtts[_i] : const Duration(milliseconds: 20);
    _i++;
    if (rtt == null) {
      return (target: target, success: false, rtt: null, error: 'loss');
    }
    return (target: target, success: true, rtt: rtt, error: null);
  }
}

/// DNS probe scripted per tick: `false` = NXDOMAIN. Ticks beyond the script
/// succeed.
class _ScriptedDns implements DnsProbe {
  _ScriptedDns(this.oks);
  final List<bool> oks;
  int _i = 0;

  @override
  Future<DnsResult> resolve(String domain, {String? resolver}) async {
    final ok = _i < oks.length ? oks[_i] : true;
    _i++;
    return (
      domain: domain,
      resolver: resolver ?? '',
      success: ok,
      elapsed: const Duration(milliseconds: 10),
      answers: ok ? 1 : 0,
      error: ok ? null : 'nxdomain',
    );
  }
}

/// Throughput probe that is never expected to run in these tests.
class _NoThroughput implements ThroughputProbe {
  @override
  Future<ThroughputResult> download(int bytes) async =>
      (bytes: 0, elapsed: Duration.zero, mbps: 0.0, success: false, error: 'n/a');

  @override
  Future<ThroughputResult> upload(int bytes) async => download(bytes);
}

/// A latency probe that always throws, to exercise the guarded probe loop.
class _ThrowingLatency implements LatencyProbe {
  @override
  Future<LatencyResult> probe(String target) async =>
      throw StateError('probe exploded');
}
const _config = NetQualityConfig(
  latencyTargets: ['t:443'],
  dohResolvers: ['https://doh.test/dns-query'],
  dnsTestDomains: ['example.com'],
  downloadUrl: 'https://speed.test/__down',
  uploadUrl: 'https://speed.test/__up',
);

OperationRouter _router({
  required FakeClock clock,
  required MonitorRegistry registry,
  required List<Duration?> latency,
  required List<bool> dns,
}) =>
    buildNetQualityRouter(
      config: _config,
      clock: clock,
      registry: registry,
      sleep: (d) async => clock.advance(d),
      latencyProbe: _ScriptedLatency(latency),
      dnsProbe: _ScriptedDns(dns),
      throughputProbe: _NoThroughput(),
    );

void main() {
  test('detects loss/latency/DNS incidents and a cursor advances', () async {
    final clock = FakeClock();
    final registry = MonitorRegistry();
    final router = _router(
      clock: clock,
      registry: registry,
      // 8 ticks: loss x2, then a 300ms latency spike, then a DNS failure.
      latency: [
        const Duration(milliseconds: 20),
        const Duration(milliseconds: 20),
        null,
        null,
        const Duration(milliseconds: 20),
        const Duration(milliseconds: 300),
        const Duration(milliseconds: 20),
        const Duration(milliseconds: 20),
      ],
      dns: [true, true, true, true, true, true, false, true],
    );

    final start = _json(
      await router.dispatch(
        {'operation': 'stability-start', 'interval': '15s', 'duration': '2m'},
      ),
    );
    final id = start['session_id'] as String;
    expect(id, 'sess-1');
    await registry.get(id)!.done;

    final status = _json(
      await router.dispatch({'operation': 'stability-status', 'session_id': id}),
    );
    final incidents = status['incidents'] as List;
    expect(incidents, hasLength(3));
    expect(
      incidents.map((i) => (i as Map)['type']),
      ['loss-spike', 'latency-spike', 'dns-failure'],
    );
    expect((incidents.first as Map)['severity'], 2); // two consecutive losses
    expect(status['next_cursor'], '3');

    // Cursor returns only newer incidents.
    final sinceOne = _json(
      await router.dispatch(
        {'operation': 'stability-status', 'session_id': id, 'cursor': 1},
      ),
    );
    expect((sinceOne['incidents'] as List), hasLength(2));
    final sinceAll = _json(
      await router.dispatch(
        {'operation': 'stability-status', 'session_id': id, 'cursor': 3},
      ),
    );
    expect((sinceAll['incidents'] as List), isEmpty);

    final stop = _json(
      await router.dispatch({'operation': 'stability-stop', 'session_id': id}),
    );
    expect(stop['verdict'], 'unstable');
    expect(stop['incident_count'], 3);
    expect((stop['latency'] as Map)['loss_percent'], 25.0); // 2 of 8
  });

  test('a clean run yields a stable verdict and no incidents', () async {
    final clock = FakeClock();
    final registry = MonitorRegistry();
    final router = _router(
      clock: clock,
      registry: registry,
      latency: List<Duration?>.filled(4, const Duration(milliseconds: 20)),
      dns: List<bool>.filled(4, true),
    );
    final start = _json(await router.dispatch(
      {'operation': 'stability-start', 'interval': '15s', 'duration': '1m'},
    ));
    final id = start['session_id'] as String;
    await registry.get(id)!.done;
    final stop = _json(
      await router.dispatch({'operation': 'stability-stop', 'session_id': id}),
    );
    expect(stop['verdict'], 'stable');
    expect(stop['incident_count'], 0);
    expect(stop['summary'], contains('Stable'));
  });

  test('incident retention cap sets incidents_truncated', () async {
    final clock = FakeClock();
    final monitor = Monitor(
      id: 'm',
      config: MonitorConfig(
        interval: const Duration(seconds: 15),
        duration: const Duration(seconds: 90), // 6 ticks
        probes: {'latency'},
        includeThroughput: false,
        throughputEvery: const Duration(minutes: 5),
        target: 't',
        resolver: 'r',
        domain: 'd',
        maxIncidents: 2,
      ),
      probes: SpotProbes(
        latency: _ScriptedLatency([
          null,
          const Duration(milliseconds: 20),
          null,
          const Duration(milliseconds: 20),
          null,
          const Duration(milliseconds: 20),
        ]),
        dns: _ScriptedDns(const []),
        throughput: _NoThroughput(),
      ),
      clock: clock,
      sleep: (d) async => clock.advance(d),
    );
    await monitor.run();
    final report = monitor.report();
    expect(report.incidents, hasLength(2)); // 3rd loss exceeded the cap
    expect(report.incidentsTruncated, isTrue);
  });

  test('stability-start is rejected when the active cap is reached', () async {
    final clock = FakeClock();
    final registry = MonitorRegistry(maxActive: 1);
    // Register a session that is left running (never run) to fill the cap.
    registry.register(
      (id) => Monitor(
        id: id,
        config: MonitorConfig(
          interval: const Duration(seconds: 15),
          probes: {'latency'},
          includeThroughput: false,
          throughputEvery: const Duration(minutes: 5),
          target: 't',
          resolver: 'r',
          domain: 'd',
        ),
        probes: SpotProbes(
          latency: _ScriptedLatency(const []),
          dns: _ScriptedDns(const []),
          throughput: _NoThroughput(),
        ),
        clock: clock,
        sleep: (d) async {},
      ),
    );
    final router = _router(
      clock: clock,
      registry: registry,
      latency: const [],
      dns: const [],
    );
    final result = await router
        .dispatch({'operation': 'stability-start', 'duration': '1m'});
    expect(
      (result.content.first as TextContent).text,
      contains('Too many active'),
    );
  });

  test('stability-stop interrupts the inter-tick sleep and returns promptly',
      () async {
    final clock = FakeClock();
    final registry = MonitorRegistry();
    // A sleep that never completes on its own: only requestStop() can unblock
    // the loop, proving the stop is not gated on the interval.
    final neverElapses = Completer<void>();
    final router = buildNetQualityRouter(
      config: _config,
      clock: clock,
      registry: registry,
      sleep: (_) => neverElapses.future,
      latencyProbe: _ScriptedLatency(const [Duration(milliseconds: 20)]),
      dnsProbe: _ScriptedDns(const [true]),
      throughputProbe: _NoThroughput(),
    );
    final start = _json(await router.dispatch(
      {'operation': 'stability-start', 'interval': '1h', 'duration': '2h'},
    ));
    final id = start['session_id'] as String;

    final stop = _json(
      await router
          .dispatch({'operation': 'stability-stop', 'session_id': id})
          .timeout(const Duration(seconds: 5)),
    );
    expect(stop['operation'], 'stability-stop');
    expect(stop['state'], 'finished');
    // The injected sleep never completed — the stop signal unblocked the loop.
    expect(neverElapses.isCompleted, isFalse);

    // A second stop on the finished session still returns its report promptly.
    final stopAgain = _json(
      await router
          .dispatch({'operation': 'stability-stop', 'session_id': id})
          .timeout(const Duration(seconds: 5)),
    );
    expect(stopAgain['state'], 'finished');
  });

  test('elapsed and ticks freeze once the session finishes', () async {
    final clock = FakeClock();
    final registry = MonitorRegistry();
    final router = _router(
      clock: clock,
      registry: registry,
      latency: List<Duration?>.filled(4, const Duration(milliseconds: 20)),
      dns: List<bool>.filled(4, true),
    );
    final start = _json(await router.dispatch(
      {'operation': 'stability-start', 'interval': '15s', 'duration': '1m'},
    ));
    final id = start['session_id'] as String;
    await registry.get(id)!.done;

    final atFinish = _json(await router
        .dispatch({'operation': 'stability-status', 'session_id': id}));
    final elapsedAtFinish = atFinish['elapsed_seconds'];
    final ticksAtFinish = atFinish['ticks'];

    // Advance time well past finish; a finished session must not keep growing.
    clock.advance(const Duration(minutes: 30));

    final later = _json(await router
        .dispatch({'operation': 'stability-status', 'session_id': id}));
    expect(later['elapsed_seconds'], elapsedAtFinish);
    expect(later['ticks'], ticksAtFinish);

    final list = _json(await router.dispatch({'operation': 'stability-list'}));
    final entry = (list['sessions'] as List)
        .cast<Map>()
        .firstWhere((s) => s['session_id'] == id);
    expect(entry['elapsed_seconds'], elapsedAtFinish);

    final stop = _json(await router
        .dispatch({'operation': 'stability-stop', 'session_id': id}));
    expect(stop['elapsed_seconds'], elapsedAtFinish);
  });

  test('a throwing probe is recorded as a probe-error and finishes cleanly',
      () async {
    final clock = FakeClock();
    final registry = MonitorRegistry();
    final router = buildNetQualityRouter(
      config: _config,
      clock: clock,
      registry: registry,
      sleep: (d) async => clock.advance(d),
      latencyProbe: _ThrowingLatency(),
      dnsProbe: _ScriptedDns(const [true, true, true]),
      throughputProbe: _NoThroughput(),
    );
    final start = _json(await router.dispatch({
      'operation': 'stability-start',
      'interval': '15s',
      'duration': '45s',
      'probes': 'latency',
    }));
    final id = start['session_id'] as String;
    // No unhandled async error escapes the unawaited run(); it finishes.
    await registry.get(id)!.done.timeout(const Duration(seconds: 5));

    final status = _json(await router
        .dispatch({'operation': 'stability-status', 'session_id': id}));
    expect(status['state'], 'finished');
    expect(status['tick_errors'], greaterThan(0));
    final incidents = (status['incidents'] as List).cast<Map>();
    expect(incidents.any((i) => i['type'] == 'probe-error'), isTrue);
  });

  test('MonitorRegistry caps finished sessions and never evicts running ones',
      () async {
    final clock = FakeClock();
    final registry = MonitorRegistry(maxFinished: 3);

    Monitor build(String id) => Monitor(
          id: id,
          config: MonitorConfig(
            interval: const Duration(seconds: 15),
            duration: const Duration(seconds: 15),
            probes: {'latency'},
            includeThroughput: false,
            throughputEvery: const Duration(minutes: 5),
            target: 't',
            resolver: 'r',
            domain: 'd',
          ),
          probes: SpotProbes(
            latency: _ScriptedLatency(const [Duration(milliseconds: 20)]),
            dns: _ScriptedDns(const []),
            throughput: _NoThroughput(),
          ),
          clock: clock,
          sleep: (d) async => clock.advance(d),
        );

    // A running session registered first (never run → stays running).
    final running = registry.register(build);

    // Finish five more sessions.
    for (var i = 0; i < 5; i++) {
      final m = registry.register(build);
      await m.run();
    }

    final ids = registry.sessions.map((m) => m.id).toList();
    expect(ids, contains(running.id));
    expect(registry.get(running.id)!.state, SessionState.running);
    // Only the newest three finished sessions are retained (oldest evicted).
    final finishedIds = ids.where((x) => x != running.id).toList();
    expect(finishedIds, ['sess-4', 'sess-5', 'sess-6']);
  });
}
