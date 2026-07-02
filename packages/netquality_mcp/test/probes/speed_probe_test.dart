import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:mcp_core/testing.dart';
import 'package:netquality_mcp/src/probes/probe.dart';
import 'package:netquality_mcp/src/probes/speed_probe.dart';
import 'package:test/test.dart';

/// A client whose response headers arrive but whose body stream never emits or
/// closes — used to prove the download deadline covers the body read.
class _StalledClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        StreamController<List<int>>().stream,
        200,
        request: request,
      );
}
void main() {
  group('HttpThroughputProbe.download', () {
    test('counts received bytes and computes Mbps from clock elapsed', () async {
      final clock = FakeClock();
      final client = FakeHttpClient.handler((request) {
        expect(request.url.queryParameters['bytes'], '1000000');
        clock.advance(const Duration(milliseconds: 80));
        return FakeResponse(200, body: 'a' * 1000000);
      });
      final result = await HttpThroughputProbe(
        client: client,
        clock: clock,
        downloadUrl: 'https://speed.example/__down',
      ).download(1000000);
      expect(result.success, isTrue);
      expect(result.bytes, 1000000);
      expect(result.elapsed, const Duration(milliseconds: 80));
      // 1e6 bytes * 8 / 0.08 s / 1e6 = 100 Mbps
      expect(result.mbps, closeTo(100, 1e-9));
    });

    test('a non-200 response is a failure', () async {
      final client =
          FakeHttpClient.handler((_) => FakeResponse(503, body: ''));
      final result = await HttpThroughputProbe(client: client, clock: FakeClock())
          .download(1000);
      expect(result.success, isFalse);
      expect(result.error, contains('503'));
    });

    test('a 2xx non-200 (204) counts as success', () async {
      final client =
          FakeHttpClient.handler((_) => FakeResponse(204, body: ''));
      final result = await HttpThroughputProbe(client: client, clock: FakeClock())
          .download(1000);
      expect(result.success, isTrue);
    });

    test('a stalled body stream times out instead of hanging', () async {
      final result = await HttpThroughputProbe(
        client: _StalledClient(),
        clock: FakeClock(),
        timeout: const Duration(milliseconds: 100),
      ).download(1000);
      expect(result.success, isFalse);
      expect(result.error, 'timeout');
    });
  });

  group('HttpThroughputProbe.upload', () {
    test('sends N bytes and computes Mbps from clock elapsed', () async {
      final clock = FakeClock();
      final client = FakeHttpClient.handler((request) {
        expect(request.body.length, 500000);
        clock.advance(const Duration(milliseconds: 200));
        return FakeResponse(200, body: 'ok');
      });
      final result = await HttpThroughputProbe(
        client: client,
        clock: clock,
        uploadUrl: 'https://speed.example/__up',
      ).upload(500000);
      expect(result.success, isTrue);
      expect(result.bytes, 500000);
      expect(result.elapsed, const Duration(milliseconds: 200));
      // 5e5 bytes * 8 / 0.2 s / 1e6 = 20 Mbps
      expect(result.mbps, closeTo(20, 1e-9));
    });

    test('a 2xx non-200 (201) counts as success', () async {
      final client =
          FakeHttpClient.handler((_) => FakeResponse(201, body: 'ok'));
      final result = await HttpThroughputProbe(client: client, clock: FakeClock())
          .upload(1000);
      expect(result.success, isTrue);
    });
  });

  group('mbpsFromBytes', () {
    test('returns 0 for a zero or negative elapsed', () {
      expect(mbpsFromBytes(1000, Duration.zero), 0);
    });
  });
}
