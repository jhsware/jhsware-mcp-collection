import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:netquality_mcp/netquality_mcp.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

void main() {
  group('netquality operation surface', () {
    test('exposes exactly the nine operations in order', () {
      expect(netQualityOperations, <String>[
        'latency',
        'dns',
        'download',
        'upload',
        'spot-check',
        'stability-start',
        'stability-status',
        'stability-stop',
        'stability-list',
      ]);
    });

    test('no operation is confirm-gated (all are measurements)', () {
      expect(disruptiveOperations, isEmpty);
    });

    test('merged input schema carries every documented parameter', () {
      final properties = buildNetQualityRouter().buildInputSchema().properties!;
      expect(
        properties.keys,
        containsAll(<String>[
          'operation',
          // spot
          'samples',
          'interval_ms',
          'target',
          'domain',
          'resolver',
          'bytes',
          'skip_speed',
          'download_bytes',
          'upload_bytes',
          // stability
          'duration',
          'interval',
          'probes',
          'include_throughput',
          'label',
          'session_id',
          'cursor',
        ]),
      );
    });
  });

  group('netquality dispatch', () {
    test('an unknown operation returns an actionable error', () async {
      final result =
          await buildNetQualityRouter().dispatch({'operation': 'frobnicate'});
      expect(_text(result), contains('Unknown operation "frobnicate"'));
    });

    test('a missing operation returns an actionable error', () async {
      final result = await buildNetQualityRouter().dispatch(<String, dynamic>{});
      expect(_text(result), contains('operation parameter is required'));
    });

    test('stability-status for an unknown session is actionable', () async {
      final result = await buildNetQualityRouter()
          .dispatch({'operation': 'stability-status', 'session_id': 'nope'});
      expect(_text(result), contains('Unknown session'));
    });

    test('stability-list starts empty (no network)', () async {
      final result =
          await buildNetQualityRouter().dispatch({'operation': 'stability-list'});
      final json = jsonDecode(_text(result)) as Map<String, dynamic>;
      expect(json['sessions'], isEmpty);
    });
  });

  group('netquality server', () {
    test('builds with and without a config', () {
      expect(createNetQualityServer(), isNotNull);
      expect(
        createNetQualityServer(NetQualityConfig.parse(const ['--insecure-tls'])),
        isNotNull,
      );
    });
  });
}
