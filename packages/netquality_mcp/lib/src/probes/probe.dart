import 'package:http/http.dart' as http;
import 'package:mcp_core/mcp_core.dart';

import '../config.dart';

/// The outcome of a single latency probe to a `host:port` target.
///
/// [rtt] is the connect/round-trip time on success and `null` on failure;
/// [error] carries a short reason when [success] is `false`.
typedef LatencyResult = ({
  String target,
  bool success,
  Duration? rtt,
  String? error,
});

/// The outcome of a single throughput probe (download or upload).
///
/// [mbps] is megabits per second over [elapsed]; on failure [success] is
/// `false` and [error] is set.
typedef ThroughputResult = ({
  int bytes,
  Duration elapsed,
  double mbps,
  bool success,
  String? error,
});

/// The outcome of resolving one [domain] against one [resolver].
///
/// [elapsed] is the resolution time and [answers] the answer-record count, both
/// `null` on failure.
typedef DnsResult = ({
  String domain,
  String resolver,
  bool success,
  Duration? elapsed,
  int? answers,
  String? error,
});

/// Probes round-trip latency to a single `host:port` target.
///
/// Implementations measure with an injected [Clock] and (where they probe over
/// HTTP) an injected [http.Client], so they can be tested fully offline.
abstract interface class LatencyProbe {
  /// Probes [target] (`host:port`) once.
  Future<LatencyResult> probe(String target);
}

/// Probes downlink/uplink throughput by transferring a fixed number of bytes.
abstract interface class ThroughputProbe {
  /// Downloads [bytes] bytes and reports the achieved throughput.
  Future<ThroughputResult> download(int bytes);

  /// Uploads [bytes] bytes and reports the achieved throughput.
  Future<ThroughputResult> upload(int bytes);
}

/// Resolves a domain over DNS-over-HTTPS (JSON) and times it.
abstract interface class DnsProbe {
  /// Resolves [domain]. When [resolver] is `null`, an implementation iterates
  /// the configured resolvers; otherwise it queries the given resolver URL.
  Future<DnsResult> resolve(String domain, {String? resolver});
}

/// The shared dependencies every probe is constructed with.
///
/// Bundles the injected [http.Client] and [Clock] with the [NetQualityConfig]
/// defaults, so concrete probes (added in later work) and their tests can be
/// wired with a `FakeHttpClient` + `FakeClock` and run fully offline.
class ProbeContext {
  /// Creates a probe context. [config] defaults to the public defaults.
  ProbeContext({
    required this.client,
    required this.clock,
    this.config = const NetQualityConfig(),
  });

  /// The HTTP client used for all network probes (inject a fake in tests).
  final http.Client client;

  /// The time source used for all elapsed-time measurements.
  final Clock clock;

  /// Endpoint defaults and optional overrides.
  final NetQualityConfig config;
}

/// Computes throughput in megabits per second from [bytes] transferred over
/// [elapsed].
///
/// Returns `0` when [elapsed] is zero or negative, avoiding a divide-by-zero
/// for an instantaneous or unmeasured transfer.
double mbpsFromBytes(int bytes, Duration elapsed) {
  final micros = elapsed.inMicroseconds;
  if (micros <= 0) return 0;
  final seconds = micros / Duration.microsecondsPerSecond;
  return bytes * 8 / seconds / 1000000;
}
