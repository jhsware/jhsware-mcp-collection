@Tags(['regression'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:netquality_mcp/netquality_mcp.dart';
import 'package:test/test.dart';

Object? _text(CallToolResult result) =>
    jsonDecode((result.content.first as TextContent).text);

Object? _golden(String name) =>
    jsonDecode(File('test/golden/$name').readAsStringSync());

/// A latency probe that always returns a fixed RTT (deterministic goldens).
class _FixedLatencyProbe implements LatencyProbe {
  _FixedLatencyProbe(this.rtt);

  final Duration rtt;

  @override
  Future<LatencyResult> probe(String target) async =>
      (target: target, success: true, rtt: rtt, error: null);
}

const _config = NetQualityConfig(
  latencyTargets: ['test.target:443'],
  dohResolvers: ['https://doh.test/dns-query'],
  dnsTestDomains: ['example.com'],
  downloadUrl: 'https://speed.test/__down',
  uploadUrl: 'https://speed.test/__up',
);

/// A router whose DNS/throughput probes run over a fake transport that advances
/// [clock] deterministically, and whose latency probe is a fixed 20 ms.
OperationRouter _router(FakeClock clock) => buildNetQualityRouter(
      config: _config,
      clock: clock,
      client: FakeHttpClient.handler((request) {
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
      }),
      latencyProbe: _FixedLatencyProbe(const Duration(milliseconds: 20)),
    );

void main() {
  test('latency matches the golden output', () async {
    final result = await _router(FakeClock())
        .dispatch({'operation': 'latency', 'samples': 3, 'interval_ms': 0});
    expect(_text(result), _golden('latency.json'));
  });

  test('dns matches the golden output', () async {
    final result = await _router(FakeClock()).dispatch({'operation': 'dns'});
    expect(_text(result), _golden('dns.json'));
  });

  test('download matches the golden output', () async {
    final result = await _router(FakeClock())
        .dispatch({'operation': 'download', 'bytes': 1000000});
    expect(_text(result), _golden('download.json'));
  });

  test('upload matches the golden output', () async {
    final result = await _router(FakeClock())
        .dispatch({'operation': 'upload', 'bytes': 500000});
    expect(_text(result), _golden('upload.json'));
  });

  test('spot-check matches the golden output', () async {
    final result = await _router(FakeClock()).dispatch({
      'operation': 'spot-check',
      'samples': 3,
      'interval_ms': 0,
      'download_bytes': 1000000,
      'upload_bytes': 500000,
    });
    expect(_text(result), _golden('spot_check.json'));
  });
}
