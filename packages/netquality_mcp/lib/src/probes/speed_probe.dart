import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:mcp_core/mcp_core.dart';

import '../config.dart';
import 'probe.dart';

/// A [ThroughputProbe] that measures download/upload speed over HTTP.
///
/// Download streams `GET <downloadUrl>?bytes=N` and counts received bytes;
/// upload POSTs an N-byte body to `<uploadUrl>`. Both are timed with the
/// injected [Clock] over the injected [http.Client], so tests drive them with a
/// fake client (that advances a `FakeClock`) and assert the Mbps math offline.
class HttpThroughputProbe implements ThroughputProbe {
  /// Creates a throughput probe.
  HttpThroughputProbe({
    required this.client,
    required this.clock,
    this.downloadUrl = NetQualityConfig.defaultDownloadUrl,
    this.uploadUrl = NetQualityConfig.defaultUploadUrl,
    this.timeout = const Duration(seconds: 30),
  });

  /// HTTP client (inject a fake in tests).
  final http.Client client;

  /// Time source for the transfer measurement.
  final Clock clock;

  /// Download endpoint; `?bytes=N` selects the payload size.
  final String downloadUrl;

  /// Upload endpoint; the request body carries N bytes.
  final String uploadUrl;

  /// Per-transfer timeout.
  final Duration timeout;

  @override
  Future<ThroughputResult> download(int bytes) async {
    final uri = Uri.parse(downloadUrl)
        .replace(queryParameters: <String, String>{'bytes': '$bytes'});
    final start = clock.elapsed;
    var received = 0;
    try {
      // One deadline covers the send AND the full body read: a stalled body
      // stream must not hang past `timeout`.
      Future<int> transfer() async {
        final response = await client.send(http.Request('GET', uri));
        await for (final chunk in response.stream) {
          received += chunk.length;
        }
        return response.statusCode;
      }

      final statusCode = await transfer().timeout(timeout);
      final elapsed = clock.elapsed - start;
      if (statusCode < 200 || statusCode >= 300) {
        return (
          bytes: received,
          elapsed: elapsed,
          mbps: 0.0,
          success: false,
          error: 'HTTP $statusCode',
        );
      }
      return (
        bytes: received,
        elapsed: elapsed,
        mbps: mbpsFromBytes(received, elapsed),
        success: true,
        error: null,
      );
    } on TimeoutException {
      return (
        bytes: received,
        elapsed: timeout,
        mbps: 0.0,
        success: false,
        error: 'timeout',
      );
    } on http.ClientException catch (failure) {
      return (
        bytes: received,
        elapsed: clock.elapsed - start,
        mbps: 0.0,
        success: false,
        error: failure.message,
      );
    }
  }

  @override
  Future<ThroughputResult> upload(int bytes) async {
    final uri = Uri.parse(uploadUrl);
    final body = Uint8List(bytes);
    final start = clock.elapsed;
    try {
      final response = await client.post(uri, body: body).timeout(timeout);
      final elapsed = clock.elapsed - start;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return (
          bytes: bytes,
          elapsed: elapsed,
          mbps: 0.0,
          success: false,
          error: 'HTTP ${response.statusCode}',
        );
      }
      return (
        bytes: bytes,
        elapsed: elapsed,
        mbps: mbpsFromBytes(bytes, elapsed),
        success: true,
        error: null,
      );
    } on TimeoutException {
      return (
        bytes: 0,
        elapsed: timeout,
        mbps: 0.0,
        success: false,
        error: 'timeout',
      );
    } on http.ClientException catch (failure) {
      return (
        bytes: 0,
        elapsed: Duration.zero,
        mbps: 0.0,
        success: false,
        error: failure.message,
      );
    }
  }
}
