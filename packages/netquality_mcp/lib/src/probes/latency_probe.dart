import 'dart:async';
import 'dart:io';

import 'package:mcp_core/mcp_core.dart';

import 'probe.dart';

/// Performs a single connect for [SocketLatencyProbe]; injected in tests.
typedef ConnectProbe = Future<void> Function(
  String host,
  int port,
  Duration timeout,
);

/// A [LatencyProbe] that measures TCP-connect round-trip time to `host:port`.
///
/// Timing uses the injected [Clock]. The connect itself is delegated to a
/// [ConnectProbe]: production uses [Socket.connect]; tests inject a fake that
/// advances a `FakeClock` (and may throw to simulate loss), so the probe runs
/// fully offline and deterministically.
class SocketLatencyProbe implements LatencyProbe {
  /// Creates a probe. [connect] defaults to a real TCP connect+close.
  SocketLatencyProbe({
    required this.clock,
    this.timeout = const Duration(seconds: 5),
    ConnectProbe? connect,
  }) : _connect = connect ?? _systemConnect;

  /// Time source for the round-trip measurement.
  final Clock clock;

  /// Per-probe connect timeout.
  final Duration timeout;

  final ConnectProbe _connect;

  static Future<void> _systemConnect(
    String host,
    int port,
    Duration timeout,
  ) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    socket.destroy();
  }

  @override
  Future<LatencyResult> probe(String target) async {
    final parsed = parseTarget(target);
    if (parsed == null) {
      return (
        target: target,
        success: false,
        rtt: null,
        error: 'invalid target "$target" (expected host:port)',
      );
    }
    final (host, port) = parsed;
    final start = clock.elapsed;
    try {
      await _connect(host, port, timeout);
      return (
        target: target,
        success: true,
        rtt: clock.elapsed - start,
        error: null,
      );
    } on SocketException catch (failure) {
      return (
        target: target,
        success: false,
        rtt: null,
        error: failure.message,
      );
    } on TimeoutException {
      return (
        target: target,
        success: false,
        rtt: null,
        error: 'connect timed out',
      );
    }
  }
}

/// Parses a `host:port` [target] into its parts.
///
/// A bare host (no `:port`) defaults to port 443. Returns `null` when the
/// target is empty or the port is not a valid 1–65535 integer.
(String, int)? parseTarget(String target) {
  final trimmed = target.trim();
  if (trimmed.isEmpty) return null;
  final colon = trimmed.lastIndexOf(':');
  if (colon < 0) return (trimmed, 443);
  final host = trimmed.substring(0, colon);
  final port = int.tryParse(trimmed.substring(colon + 1));
  if (host.isEmpty || port == null || port < 1 || port > 65535) return null;
  return (host, port);
}
