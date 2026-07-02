import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mcp_core/mcp_core.dart';

import '../config.dart';
import 'probe.dart';

/// A [DnsProbe] that resolves names over DNS-over-HTTPS (JSON).
///
/// Issues a GET with `name` and `type` query parameters (merged with any params
/// already present in the resolver URL) and the `accept: application/dns-json`
/// header — the shape shared by Cloudflare (`cloudflare-dns.com/dns-query`) and
/// Google (`dns.google/resolve`) — and parses the `Status` (0 = NOERROR) and
/// `Answer` fields. When [resolve] is called without an explicit resolver, every
/// configured resolver is tried in order until one succeeds (the last failure is
/// returned if all fail). Network I/O goes through the injected [http.Client];
/// timing uses the injected [Clock], so the probe runs fully offline in tests.
class DohDnsProbe implements DnsProbe {
  /// Creates a DoH probe.
  DohDnsProbe({
    required this.client,
    required this.clock,
    this.resolvers = NetQualityConfig.defaultDohResolvers,
    this.type = 'A',
    this.timeout = const Duration(seconds: 5),
  });

  /// HTTP client (inject a fake in tests).
  final http.Client client;

  /// Time source for the resolution measurement.
  final Clock clock;

  /// Resolvers used when [resolve] is called without an explicit one.
  final List<String> resolvers;

  /// DNS record type to request.
  final String type;

  /// Per-query timeout.
  final Duration timeout;

  @override
  Future<DnsResult> resolve(String domain, {String? resolver}) async {
    // An explicit resolver is used alone; otherwise every configured resolver
    // is tried in order until one succeeds. The last failure is returned when
    // all attempts fail.
    final targets =
        resolver != null ? <String>[resolver] : List<String>.of(resolvers);
    if (targets.isEmpty) {
      return _fail(domain, '', null, 'no resolver configured');
    }
    DnsResult? lastFailure;
    for (final target in targets) {
      final result = await _resolveOne(domain, target);
      if (result.success) return result;
      lastFailure = result;
    }
    return lastFailure!;
  }

  Future<DnsResult> _resolveOne(String domain, String target) async {
    if (target.isEmpty) {
      return _fail(domain, target, null, 'no resolver configured');
    }
    final base = Uri.parse(target);
    // Merge the query so a resolver URL that already carries params (e.g.
    // `?ct=application/dns-json`) keeps them.
    final uri = base.replace(queryParameters: <String, String>{
      ...base.queryParameters,
      'name': domain,
      'type': type,
    });
    final start = clock.elapsed;
    try {
      final response = await client.get(
        uri,
        headers: const {'accept': 'application/dns-json'},
      ).timeout(timeout);
      final elapsed = clock.elapsed - start;
      if (response.statusCode != 200) {
        return _fail(domain, target, elapsed, 'HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return _fail(domain, target, elapsed, 'malformed DoH response');
      }
      final status = decoded['Status'];
      final answer = decoded['Answer'];
      final answerCount = answer is List ? answer.length : 0;
      final ok = status == 0 && answerCount > 0;
      return (
        domain: domain,
        resolver: target,
        success: ok,
        elapsed: elapsed,
        answers: answerCount,
        error: ok ? null : 'DNS status $status',
      );
    } on TimeoutException {
      return _fail(domain, target, null, 'timeout');
    } on http.ClientException catch (failure) {
      return _fail(domain, target, null, failure.message);
    } on FormatException {
      return _fail(domain, target, null, 'invalid JSON in DoH response');
    }
  }

  DnsResult _fail(
    String domain,
    String resolver,
    Duration? elapsed,
    String error,
  ) =>
      (
        domain: domain,
        resolver: resolver,
        success: false,
        elapsed: elapsed,
        answers: null,
        error: error,
      );
}
