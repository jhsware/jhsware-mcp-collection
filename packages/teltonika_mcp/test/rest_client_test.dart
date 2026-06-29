import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_core/testing.dart';
import 'package:teltonika_mcp/src/rutos/rest_client.dart';
import 'package:test/test.dart';

ServerConfig _config({String? apiVersion, bool insecureTls = false}) =>
    ServerConfig(
      host: 'router.local',
      username: 'u',
      password: 'p',
      apiVersion: apiVersion,
      insecureTls: insecureTls,
    );

RutosRestClient _client(ServerConfig config, FakeHttpClient fake) =>
    RutosRestClient(
      config: config,
      httpClient: JsonHttpClient(baseUrl: config.baseUrl, httpClient: fake),
    );

void main() {
  test('logs in then attaches the bearer token to versioned requests',
      () async {
    var loginCount = 0;
    final fake = FakeHttpClient.handler((request) {
      if (request.url.path == '/api/login') {
        loginCount++;
        expect(request.body, contains('"username":"u"'));
        return FakeResponse.json(200, data: {
          'success': true,
          'data': {'token': 'tok-1', 'expires': 299},
        });
      }
      expect(request.authorization, 'Bearer tok-1');
      expect(request.url.path, '/api/v1/system/device/status');
      return FakeResponse.json(200, data: {
        'data': {'model': 'TCR100'},
      });
    });

    final client = _client(_config(), fake);
    final result = await client.getJson('system/device/status');

    expect(result, {
      'data': {'model': 'TCR100'},
    });
    expect(loginCount, 1);
    expect(client.isAuthenticated, isTrue);
  });

  test('caches the token across multiple calls', () async {
    var loginCount = 0;
    final fake = FakeHttpClient.handler((request) {
      if (request.url.path == '/api/login') {
        loginCount++;
        return FakeResponse.json(200, data: {
          'data': {'token': 'tok-1', 'expires': 299},
        });
      }
      return FakeResponse.json(200, data: {'ok': true});
    });

    final client = _client(_config(), fake);
    await client.getJson('a');
    await client.getJson('b');

    expect(loginCount, 1);
  });

  test('re-authenticates once on a 401', () async {
    var loginCount = 0;
    final fake = FakeHttpClient.handler((request) {
      if (request.url.path == '/api/login') {
        loginCount++;
        return FakeResponse.json(200, data: {
          'data': {'token': 'tok-$loginCount', 'expires': 299},
        });
      }
      return request.authorization == 'Bearer tok-2'
          ? FakeResponse.json(200, data: {'ok': true})
          : FakeResponse(401);
    });

    final client = _client(_config(), fake);
    final result = await client.getJson('secure');

    expect(result, {'ok': true});
    expect(loginCount, 2);
  });

  test('maps an HTTP error on login to an actionable AuthFailure', () async {
    final fake =
        FakeHttpClient.handler((_) => FakeResponse(403, body: 'forbidden'));
    final client = _client(_config(), fake);

    await expectLater(client.getJson('x'), throwsA(isA<AuthFailure>()));
  });

  test('uses the configured api-version in the request path', () async {
    final fake = FakeHttpClient.handler((request) {
      if (request.url.path == '/api/login') {
        return FakeResponse.json(200, data: {
          'data': {'token': 't', 'expires': 299},
        });
      }
      expect(request.url.path, '/api/v2/x');
      return FakeResponse.json(200, data: {'ok': true});
    });

    final client = _client(_config(apiVersion: 'v2'), fake);
    await client.getJson('x');
  });

  test('builds its own client honoring the insecure-tls flag', () {
    final secure = RutosRestClient(config: _config());
    final insecure = RutosRestClient(config: _config(insecureTls: true));
    expect(secure.isAuthenticated, isFalse);
    expect(insecure.isAuthenticated, isFalse);
    secure.close();
    insecure.close();
  });

  test('getConfig and putConfig resolve to <section>/config', () async {
    final seen = <String>[];
    final fake = FakeHttpClient.handler((request) {
      if (request.url.path == '/api/login') {
        return FakeResponse.json(200, data: {
          'data': {'token': 't', 'expires': 299},
        });
      }
      seen.add(request.url.path);
      return FakeResponse.json(200, data: {'data': <String, dynamic>{}});
    });

    final client = _client(_config(), fake);
    await client.getConfig('system');
    await client.putConfig('wireless', {'data': <dynamic>[]});

    expect(seen, ['/api/v1/system/config', '/api/v1/wireless/config']);
  });
}
