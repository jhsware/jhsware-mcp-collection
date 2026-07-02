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
/// Supports IPv4/hostnames (`host`, `host:port`), bracketed IPv6
/// (`[::1]`, `[::1]:443`) and bare IPv6 (`2606:4700::1111`, treated as the
/// address with the default port). A target with no explicit port defaults to
/// port 443. Returns `null` when the target is empty or the port is not a valid
/// 1–65535 integer.
(String, int)? parseTarget(String target) {
  final trimmed = target.trim();
  if (trimmed.isEmpty) return null;

  // Bracketed IPv6: [addr] or [addr]:port.
  if (trimmed.startsWith('[')) {
    final close = trimmed.indexOf(']');
    if (close < 1) return null;
    final host = trimmed.substring(1, close);
    if (host.isEmpty) return null;
    final rest = trimmed.substring(close + 1);
    if (rest.isEmpty) return (host, 443);
    if (!rest.startsWith(':')) return null;
    final port = int.tryParse(rest.substring(1));
    if (port == null || port < 1 || port > 65535) return null;
    return (host, port);
  }

  // Bare IPv6 (no brackets): 2+ colons means the whole string is the address;
  // there is no unambiguous `:port` suffix, so default the port.
  if (':'.allMatches(trimmed).length >= 2) {
    return (trimmed, 443);
  }

  final colon = trimmed.lastIndexOf(':');
  if (colon < 0) return (trimmed, 443);
  final host = trimmed.substring(0, colon);
  final port = int.tryParse(trimmed.substring(colon + 1));
  if (host.isEmpty || port == null || port < 1 || port > 65535) return null;
  return (host, port);
}
