import 'dart:async';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:test/test.dart';

void main() {
  group('JsonHttpClient success', () {
    test('GET decodes a JSON object and injects the bearer token', () async {
      final fake = FakeHttpClient.queue([
        FakeResponse.json(200, data: {'ok': true, 'value': 42}),
      ]);
      final client = JsonHttpClient(
        baseUrl: 'https://device.local/',
        tokenProvider: ({bool forceRefresh = false}) => 'tok-1',
        httpClient: fake,
      );

      expect(await client.getJson('/api/status'), {'ok': true, 'value': 42});
      expect(fake.requestCount, 1);
      final request = fake.requests.single;
      expect(request.method, 'GET');
      expect(request.url.toString(), 'https://device.local/api/status');
      expect(request.authorization, 'Bearer tok-1');
    });

    test('POST serialises the JSON body', () async {
      final fake = FakeHttpClient.queue([
        FakeResponse.json(200, data: {'created': true}),
      ]);
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        httpClient: fake,
      );

      expect(await client.postJson('/api/items', body: {'name': 'x'}), {
        'created': true,
      });
      expect(fake.requests.single.body, '{"name":"x"}');
    });

    test('an empty response body decodes to an empty map', () async {
      final fake = FakeHttpClient.queue([FakeResponse(204)]);
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        httpClient: fake,
      );

      expect(await client.deleteJson('/api/items/1'), isEmpty);
    });

    test('a non-object JSON body is wrapped under a data key', () async {
      final fake = FakeHttpClient.queue([
        FakeResponse.json(200, data: [1, 2, 3]),
      ]);
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        httpClient: fake,
      );

      expect(await client.getJson('/api/list'), {
        'data': [1, 2, 3],
      });
    });
  });

  group('JsonHttpClient re-auth on 401', () {
    test('refreshes the token once and retries', () async {
      var refreshCount = 0;
      final fake = FakeHttpClient.handler((request) {
        return request.authorization == 'Bearer fresh'
            ? FakeResponse.json(200, data: {'ok': true})
            : FakeResponse(401);
      });
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        tokenProvider: ({bool forceRefresh = false}) {
          if (forceRefresh) refreshCount++;
          return forceRefresh ? 'fresh' : 'stale';
        },
        httpClient: fake,
      );

      expect(await client.getJson('/api/secure'), {'ok': true});
      expect(refreshCount, 1);
      expect(fake.requestCount, 2);
      expect(fake.requests.first.authorization, 'Bearer stale');
      expect(fake.requests.last.authorization, 'Bearer fresh');
    });

    test('throws AuthFailure when re-auth still yields 401', () async {
      final fake = FakeHttpClient.handler((_) => FakeResponse(401));
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        tokenProvider: ({bool forceRefresh = false}) => 'whatever',
        httpClient: fake,
      );

      await expectLater(
        client.getJson('/api/secure'),
        throwsA(isA<AuthFailure>()),
      );
      expect(fake.requestCount, 2);
    });

    test('does not retry when there is no token provider', () async {
      final fake = FakeHttpClient.handler((_) => FakeResponse(401));
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        httpClient: fake,
      );

      await expectLater(
        client.getJson('/api/secure'),
        throwsA(isA<AuthFailure>()),
      );
      expect(fake.requestCount, 1);
    });
  });

  group('JsonHttpClient error mapping', () {
    test('maps a 500 to HttpFailure carrying status and body', () async {
      final fake = FakeHttpClient.queue([FakeResponse(500, body: 'boom')]);
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        httpClient: fake,
      );

      await expectLater(
        client.getJson('/api/x'),
        throwsA(
          isA<HttpFailure>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.body, 'body', 'boom'),
        ),
      );
    });
  });

  group('JsonHttpClient timeout', () {
    test('times out a slow request', () async {
      final fake = FakeHttpClient.handler((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return FakeResponse.json(200, data: {'late': true});
      });
      final client = JsonHttpClient(
        baseUrl: 'https://device.local',
        timeout: const Duration(milliseconds: 20),
        httpClient: fake,
      );

      await expectLater(
        client.getJson('/api/slow'),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('JsonHttpClient TLS flag', () {
    test('builds a usable client whether or not insecureTls is set', () {
      final secure = JsonHttpClient(baseUrl: 'https://device.local');
      final insecure = JsonHttpClient(
        baseUrl: 'https://device.local',
        insecureTls: true,
      );
      expect(secure, isNotNull);
      expect(insecure, isNotNull);
      secure.close();
      insecure.close();
    });
  });
}
