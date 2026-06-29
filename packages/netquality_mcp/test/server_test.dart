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
          'samples',
          'interval_ms',
          'target',
          'domain',
          'resolver',
          'bytes',
          'skip_speed',
          'download_bytes',
          'upload_bytes',
          'throughput',
          'duration_minutes',
          'interval_seconds',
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

    test('the stability operations are still placeholders', () async {
      const stability = <String>[
        'stability-start',
        'stability-status',
        'stability-stop',
        'stability-list',
      ];
      for (final op in stability) {
        final result =
            await buildNetQualityRouter().dispatch({'operation': op});
        expect(_text(result), contains('not implemented yet'), reason: op);
      }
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
