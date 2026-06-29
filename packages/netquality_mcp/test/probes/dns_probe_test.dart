import 'dart:io';

import 'package:mcp_core/testing.dart';
import 'package:netquality_mcp/src/probes/dns_probe.dart';
import 'package:test/test.dart';

String _fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  group('DohDnsProbe', () {
    test('parses a successful DoH answer and times it via the clock', () async {
      final clock = FakeClock();
      final client = FakeHttpClient.handler((request) {
        expect(request.url.queryParameters['name'], 'example.com');
        expect(request.url.queryParameters['type'], 'A');
        expect(request.headers['accept'], 'application/dns-json');
        clock.advance(const Duration(milliseconds: 12));
        return FakeResponse(200, body: _fixture('doh_success.json'));
      });
      final result = await DohDnsProbe(client: client, clock: clock).resolve(
        'example.com',
        resolver: 'https://cloudflare-dns.com/dns-query',
      );
      expect(result.success, isTrue);
      expect(result.answers, 1);
      expect(result.elapsed, const Duration(milliseconds: 12));
      expect(result.error, isNull);
    });

    test('treats NXDOMAIN (Status 3) as a failure with zero answers', () async {
      final clock = FakeClock();
      final client = FakeHttpClient.handler((_) {
        clock.advance(const Duration(milliseconds: 8));
        return FakeResponse(200, body: _fixture('doh_nxdomain.json'));
      });
      final result = await DohDnsProbe(client: client, clock: clock)
          .resolve('nope.invalid', resolver: 'https://dns.google/resolve');
      expect(result.success, isFalse);
      expect(result.answers, 0);
      expect(result.error, contains('status 3'));
    });

    test('maps an HTTP error to a failure', () async {
      final client =
          FakeHttpClient.handler((_) => FakeResponse(500, body: 'boom'));
      final result = await DohDnsProbe(client: client, clock: FakeClock())
          .resolve('example.com', resolver: 'https://r.example/dns');
      expect(result.success, isFalse);
      expect(result.error, contains('HTTP 500'));
    });
  });
}
