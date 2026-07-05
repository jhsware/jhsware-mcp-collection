import 'dart:convert';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:teltonika_mcp/src/model/log_entry.dart';
import 'package:teltonika_mcp/src/rutos/rest_client.dart';
import 'package:teltonika_mcp/teltonika_mcp.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

Map<String, dynamic> _json(CallToolResult result) =>
    jsonDecode(_text(result)) as Map<String, dynamic>;

/// Builds a client whose log endpoint is scripted by [logs]; login always
/// succeeds. The shared [FakeHttpClient] is returned so a test can assert the
/// forwarded request (query params).
(RutosRestClient, FakeHttpClient) _mockClient(
  FakeResponse Function(RecordedRequest) logs, {
  String? logPath,
}) {
  final fake = FakeHttpClient.handler((request) {
    if (request.url.path == '/api/login') {
      return FakeResponse.json(
        200,
        data: {
          'data': {'token': 't', 'expires': 299},
        },
      );
    }
    return logs(request);
  });
  final config = ServerConfig(
    host: 'router.local',
    username: 'u',
    password: 'p',
  );
  final client = RutosRestClient(
    config: config,
    httpClient: JsonHttpClient(baseUrl: config.baseUrl, httpClient: fake),
    logPath: logPath,
  );
  return (client, fake);
}

Future<CallToolResult> _dispatch(
  RutosRestClient client,
  Map<String, dynamic> args,
) => buildTeltonikaRouter(client: client).dispatch(args);

FakeResponse _logResponse(List<Map<String, dynamic>> entries) =>
    FakeResponse.json(200, data: {'data': entries});

RecordedRequest _logRequest(FakeHttpClient fake) =>
    fake.requests.firstWhere((r) => r.url.path != '/api/login');

void main() {
  group('system-log operation', () {
    test('normalizes entries and returns page metadata', () async {
      final (client, _) = _mockClient(
        (_) => _logResponse([
          {
            'timestamp': '2026-06-29T12:00:00Z',
            'severity': 6,
            'source': 'kernel',
            'message': 'wan link up',
          },
          {
            'timestamp': '2026-06-29T12:01:00Z',
            'severity': 3,
            'source': 'mobifd',
            'message': 'connection dropped',
          },
        ]),
      );

      final json = _json(await _dispatch(client, {'operation': 'system-log'}));
      final entries = json['entries'] as List;
      expect(entries, hasLength(2));
      expect((entries.first as Map)['severity'], 'info');
      expect((entries.last as Map)['severity'], 'err');
      expect(json['returned'], 2);
      expect(json['truncated'], false);
      expect(json['next_cursor'], isNull);
      expect((json['query'] as Map)['lines'], 100);
      expect((json['query'] as Map)['newest_first'], true);
    });

    test('fetches the documented events_log path by default', () async {
      final (client, fake) = _mockClient((_) => _logResponse([]));
      await _dispatch(client, {'operation': 'system-log'});
      expect(_logRequest(fake).url.path, '/api/v1/events_log/config/system');
    });

    test('honors a log-path override', () async {
      final (client, fake) = _mockClient(
        (_) => _logResponse([]),
        logPath: 'system/logs',
      );
      await _dispatch(client, {'operation': 'system-log'});
      expect(_logRequest(fake).url.path, '/api/v1/system/logs');
    });

    test('clamps lines above the max and forwards it as limit', () async {
      final (client, fake) = _mockClient((_) => _logResponse([]));
      await _dispatch(client, {'operation': 'system-log', 'lines': 9999});
      expect(_logRequest(fake).url.queryParameters['limit'], '1000');
    });

    test('clamps lines below the min in the echoed query', () async {
      final (client, _) = _mockClient((_) => _logResponse([]));
      final json = _json(
        await _dispatch(client, {'operation': 'system-log', 'lines': 0}),
      );
      expect((json['query'] as Map)['lines'], 1);
    });

    test('rejects an unsafe grep without calling the device', () async {
      final (client, fake) = _mockClient((_) => _logResponse([]));
      final result = await _dispatch(client, {
        'operation': 'system-log',
        'grep': 'a; rm -rf /',
      });
      expect(_text(result), contains('rejected'));
      expect(fake.requests, isEmpty);
    });

    test('filters by severity client-side', () async {
      final (client, _) = _mockClient(
        (_) => _logResponse([
          {'severity': 6, 'message': 'info one'},
          {'severity': 3, 'message': 'err one'},
          {'severity': 3, 'message': 'err two'},
        ]),
      );
      final json = _json(
        await _dispatch(client, {'operation': 'system-log', 'severity': 'err'}),
      );
      final entries = json['entries'] as List;
      expect(entries, hasLength(2));
      expect(entries.every((e) => (e as Map)['severity'] == 'err'), isTrue);
      expect((json['query'] as Map)['severity'], 'err');
    });

    test('severity filters by minimum level (keeps at-or-above)', () async {
      final (client, _) = _mockClient(
        (_) => _logResponse([
          {'severity': 3, 'message': 'err one'}, // err (more severe)
          {'severity': 4, 'message': 'warn one'}, // warning
          {'severity': 6, 'message': 'info one'}, // info (less severe)
        ]),
      );
      final json = _json(
        await _dispatch(client, {
          'operation': 'system-log',
          'severity': 'warning',
        }),
      );
      final messages = (json['entries'] as List)
          .map((e) => (e as Map)['message'])
          .toList();
      expect(messages, ['err one', 'warn one']);
    });

    test('severity accepts error/warn aliases', () async {
      final (client, _) = _mockClient(
        (_) => _logResponse([
          {'severity': 3, 'message': 'err one'},
          {'severity': 6, 'message': 'info one'},
        ]),
      );
      final json = _json(
        await _dispatch(client, {
          'operation': 'system-log',
          'severity': 'error',
        }),
      );
      final messages = (json['entries'] as List)
          .map((e) => (e as Map)['message'])
          .toList();
      expect(messages, ['err one']);
    });

    test('an unknown severity keeps all entries (tolerant)', () async {
      final (client, _) = _mockClient(
        (_) => _logResponse([
          {'severity': 3, 'message': 'err one'},
          {'severity': 6, 'message': 'info one'},
        ]),
      );
      final json = _json(
        await _dispatch(client, {
          'operation': 'system-log',
          'severity': 'bogus',
        }),
      );
      expect((json['entries'] as List), hasLength(2));
    });

    test('caps entries to lines and emits a next cursor', () async {
      final many = List.generate(
        5,
        (i) => {'severity': 6, 'message': 'line $i'},
      );
      final (client, _) = _mockClient((_) => _logResponse(many));
      final json = _json(
        await _dispatch(client, {'operation': 'system-log', 'lines': 2}),
      );
      expect(json['returned'], 2);
      expect(json['truncated'], true);
      expect(json['next_cursor'], '2');
    });

    test('continues paging from a numeric cursor', () async {
      final many = List.generate(
        5,
        (i) => {'severity': 6, 'message': 'line $i'},
      );
      final (client, fake) = _mockClient((_) => _logResponse(many));
      final json = _json(
        await _dispatch(client, {
          'operation': 'system-log',
          'lines': 2,
          'cursor': '2',
        }),
      );
      // The cursor is forwarded to the device and echoed back, and the next
      // page pointer advances past it.
      expect(_logRequest(fake).url.queryParameters['cursor'], '2');
      expect(json['next_cursor'], '4');
      expect((json['query'] as Map)['cursor'], '2');
    });

    test('truncates an overlong message with a marker', () async {
      final long = 'x' * 700;
      final (client, _) = _mockClient(
        (_) => _logResponse([
          {'severity': 6, 'message': long},
        ]),
      );
      final json = _json(await _dispatch(client, {'operation': 'system-log'}));
      final message =
          ((json['entries'] as List).first as Map)['message'] as String;
      expect(message.length, lessThan(long.length));
      expect(message, startsWith('x' * 500));
      expect(message, endsWith('…(truncated)'));
    });

    test('forwards the sort order from newest_first', () async {
      final (descClient, descFake) = _mockClient((_) => _logResponse([]));
      await _dispatch(descClient, {'operation': 'system-log'});
      expect(_logRequest(descFake).url.queryParameters['order'], 'desc');

      final (ascClient, ascFake) = _mockClient((_) => _logResponse([]));
      final json = _json(
        await _dispatch(ascClient, {
          'operation': 'system-log',
          'newest_first': false,
        }),
      );
      expect(_logRequest(ascFake).url.queryParameters['order'], 'asc');
      expect((json['query'] as Map)['newest_first'], false);
    });

    test('maps a router HTTP error to an actionable result', () async {
      final (client, _) = _mockClient((_) => FakeResponse(500, body: 'boom'));
      final result = await _dispatch(client, {'operation': 'system-log'});
      expect(_text(result), contains('HTTP 500'));
    });
  });

  group('LogEntry', () {
    test('normalizes a numeric syslog priority to a level name', () {
      expect(LogEntry.fromJson({'severity': 0}).severity, 'emerg');
      expect(LogEntry.fromJson({'priority': 4}).severity, 'warning');
      expect(LogEntry.fromJson({'severity': 7}).severity, 'debug');
    });

    test('reduces a full syslog PRI value modulo 8', () {
      // PRI 30 = facility 3 (daemon) * 8 + severity 6 (info).
      expect(LogEntry.fromJson({'priority': 30}).severity, 'info');
    });

    test('renders an epoch timestamp as UTC ISO-8601', () {
      expect(
        LogEntry.fromJson({'time': 0, 'message': 'm'}).timestamp,
        '1970-01-01T00:00:00.000Z',
      );
    });

    test('passes a string timestamp through unchanged', () {
      expect(
        LogEntry.fromJson({'timestamp': '2026-06-29T12:00:00Z'}).timestamp,
        '2026-06-29T12:00:00Z',
      );
    });
  });

  group('LogPage', () {
    test('parses a newline-delimited string body', () {
      final page = LogPage.fromResponse({'log': 'line one\nline two\n'});
      expect(page.entries, hasLength(2));
      expect(page.entries.first.message, 'line one');
    });

    test('toJson defers paging metadata to the mcp_core helper', () {
      final page = LogPage(
        entries: [LogEntry(message: 'm')],
        truncated: true,
        nextCursor: 'c1',
        total: 9,
      );
      final json = page.toJson();
      expect((json['entries'] as List), hasLength(1));
      expect(json['returned'], 1);
      expect(json['truncated'], true);
      expect(json['next_cursor'], 'c1');
      expect(json['total'], 9);
    });
  });
}
