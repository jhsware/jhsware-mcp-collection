import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:teltonika_mcp/teltonika_mcp.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

void main() {
  group('teltonika operation surface', () {
    test('exposes all 28 operations in order', () {
      expect(teltonikaOperations, hasLength(28));
      expect(teltonikaOperations.first, 'signal-status');
      expect(teltonikaOperations.last, 'restore-state');
      expect(
        teltonikaOperations,
        containsAll(<String>[
          'signal-status',
          'signal-sample',
          'serving-cell',
          'band-status',
          'sim-status',
          'set-band',
          'scan-operators',
          'set-operator',
          'connection-mode-status',
          'set-connection-mode',
          'wifi-status',
          'set-wifi',
          'data-usage',
          'set-data-limit',
          'failover-status',
          'set-ping-reboot',
          'reboot',
          'device-status',
          'firmware-status',
          'ping',
          'traceroute',
          'nslookup',
          'system-log',
          'modem-status',
          'antenna-status',
          'uplink-status',
          'save-state',
          'restore-state',
        ]),
      );
    });

    test('flags exactly the seven documented disruptive operations', () {
      // restore-state is router-disruptive but dry-run-exempt (a dry_run:true
      // preview needs no confirm); set-wifi can drop client connectivity.
      expect(
        disruptiveOperations,
        unorderedEquals(<String>[
          'set-band',
          'set-operator',
          'scan-operators',
          'set-connection-mode',
          'set-wifi',
          'reboot',
          'restore-state',
        ]),
      );
    });

    test('input schema preserves every documented parameter', () {
      final properties = buildTeltonikaRouter().buildInputSchema().properties!;
      expect(
        properties.keys,
        containsAll(<String>[
          'operation', 'samples', 'interval_ms', 'bands', 'operator_code',
          'mode', 'mac', 'radio', 'enabled', 'ssid', 'password', 'limit_mb',
          'warning_percent', 'host', 'confirm',
          // system-log parameters, merged into the single tool's schema.
          'lines', 'severity', 'since', 'until', 'grep', 'cursor',
          'newest_first',
          // save-state / restore-state parameters.
          'path', 'sections', 'overwrite', 'label', 'dry_run',
        ]),
      );
    });

    test(
      'the four new read-only operations are merged in, not confirm-gated',
      () {
        for (final op in <String>[
          'system-log',
          'modem-status',
          'antenna-status',
          'uplink-status',
        ]) {
          expect(teltonikaOperations, contains(op), reason: op);
          expect(disruptiveOperations, isNot(contains(op)), reason: op);
        }
      },
    );
  });

  group('teltonika dispatch', () {
    test('an unknown operation returns an actionable error', () async {
      final result = await buildTeltonikaRouter().dispatch({
        'operation': 'frobnicate',
      });
      expect(_text(result), contains('Unknown operation "frobnicate"'));
    });

    test('a missing operation returns an actionable error', () async {
      final result = await buildTeltonikaRouter().dispatch(<String, dynamic>{});
      expect(_text(result), contains('operation parameter is required'));
    });

    test('a disruptive operation without confirm is gated', () async {
      final result = await buildTeltonikaRouter().dispatch({
        'operation': 'reboot',
      });
      expect(_text(result), contains('disrupts the live system'));
    });

    test('a disruptive operation with confirm passes the gate', () async {
      final result = await buildTeltonikaRouter().dispatch({
        'operation': 'reboot',
        'confirm': true,
      });
      expect(_text(result), isNot(contains('disrupts the live system')));
    });

    test(
      'an implemented operation without a connection reports not-configured',
      () async {
        final result = await buildTeltonikaRouter().dispatch({
          'operation': 'signal-status',
        });
        expect(_text(result), contains('not configured'));
      },
    );
  });

  group('teltonika server', () {
    test('builds with and without a config', () {
      expect(createTeltonikaServer(), isNotNull);
      expect(
        createTeltonikaServer(
          ServerConfig(host: 'h', username: 'u', password: 'p'),
        ),
        isNotNull,
      );
    });
  });
}
