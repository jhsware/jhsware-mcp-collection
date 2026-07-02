import 'dart:io';

import 'package:mcp_core/testing.dart';
import 'package:netquality_mcp/src/probes/latency_probe.dart';
import 'package:test/test.dart';

void main() {
  group('parseTarget', () {
    test('parses host:port', () {
      expect(parseTarget('1.1.1.1:443'), ('1.1.1.1', 443));
    });

    test('defaults the port to 443 for a bare host', () {
      expect(parseTarget('8.8.8.8'), ('8.8.8.8', 443));
    });

    test('rejects empty input and out-of-range / non-numeric ports', () {
      expect(parseTarget('   '), isNull);
      expect(parseTarget('host:0'), isNull);
      expect(parseTarget('host:99999'), isNull);
      expect(parseTarget('host:abc'), isNull);
    });

    test('parses bracketed IPv6 with and without a port', () {
      expect(parseTarget('[::1]:443'), ('::1', 443));
      expect(parseTarget('[2606:4700::1111]:53'), ('2606:4700::1111', 53));
      expect(parseTarget('[::1]'), ('::1', 443));
    });

    test('treats bare IPv6 as the address with the default port', () {
      expect(parseTarget('2606:4700::1111'), ('2606:4700::1111', 443));
    });

    test('rejects a bracketed IPv6 with an invalid port', () {
      expect(parseTarget('[::1]:abc'), isNull);
      expect(parseTarget('[::1]:0'), isNull);
    });
  });

  group('SocketLatencyProbe', () {
    test('measures RTT via the clock on a successful connect', () async {
      final clock = FakeClock();
      final probe = SocketLatencyProbe(
        clock: clock,
        connect: (host, port, timeout) async {
          expect(host, '1.1.1.1');
          expect(port, 443);
          clock.advance(const Duration(milliseconds: 20));
        },
      );
      final result = await probe.probe('1.1.1.1:443');
      expect(result.success, isTrue);
      expect(result.rtt, const Duration(milliseconds: 20));
      expect(result.error, isNull);
    });

    test('records a loss when the connect throws', () async {
      final probe = SocketLatencyProbe(
        clock: FakeClock(),
        connect: (host, port, timeout) async {
          throw const SocketException('connection refused');
        },
      );
      final result = await probe.probe('1.1.1.1:443');
      expect(result.success, isFalse);
      expect(result.rtt, isNull);
      expect(result.error, contains('refused'));
    });

    test('an invalid target is a failure, not a throw', () async {
      final result = await SocketLatencyProbe(clock: FakeClock()).probe('   ');
      expect(result.success, isFalse);
      expect(result.error, contains('invalid target'));
    });
  });
}
