@Tags(['regression'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:netquality_mcp/netquality_mcp.dart';
import 'package:netquality_mcp/src/operations/stability.dart';
import 'package:test/test.dart';

Object? _text(CallToolResult result) =>
    jsonDecode((result.content.first as TextContent).text);

Object? _golden(String name) =>
    jsonDecode(File('test/golden/$name').readAsStringSync());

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

class _AlwaysOkDns implements DnsProbe {
  @override
  Future<DnsResult> resolve(String domain, {String? resolver}) async => (
        domain: domain,
        resolver: resolver ?? '',
        success: true,
        elapsed: const Duration(milliseconds: 10),
        answers: 1,
        error: null,
      );
}

class _NoThroughput implements ThroughputProbe {
  @override
  Future<ThroughputResult> download(int bytes) async =>
      (bytes: 0, elapsed: Duration.zero, mbps: 0.0, success: false, error: 'n/a');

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

void main() {
  test('the final stability report matches the golden', () async {
    final clock = FakeClock();
    final registry = MonitorRegistry();
    final router = buildNetQualityRouter(
      config: _config,
      clock: clock,
      registry: registry,
      sleep: (d) async => clock.advance(d),
      // 8 ticks @ 15s: single-tick losses at ticks 2, 4, 6 (three drops).
      latencyProbe: _ScriptedLatency([
        const Duration(milliseconds: 20),
        const Duration(milliseconds: 20),
        null,
        const Duration(milliseconds: 20),
        null,
        const Duration(milliseconds: 20),
        null,
        const Duration(milliseconds: 20),
      ]),
      dnsProbe: _AlwaysOkDns(),
      throughputProbe: _NoThroughput(),
    );

    final start = jsonDecode(
      ((await router.dispatch(
        {'operation': 'stability-start', 'interval': '15s', 'duration': '2m'},
      ))
              .content
              .first as TextContent)
          .text,
    ) as Map<String, dynamic>;
    final id = start['session_id'] as String;
    await registry.get(id)!.done;

    final stop = await router
        .dispatch({'operation': 'stability-stop', 'session_id': id});
    expect(_text(stop), _golden('stability_report.json'));
  });
}
