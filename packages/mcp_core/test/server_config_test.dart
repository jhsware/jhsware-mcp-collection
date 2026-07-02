import 'package:mcp_core/mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('ServerConfig.parse', () {
    test('parses the "--flag value" form', () {
      final config = ServerConfig.parse([
        '--host',
        'router.local',
        '--username',
        'admin',
        '--password',
        'secret',
      ]);
      expect(config.host, 'router.local');
      expect(config.username, 'admin');
      expect(config.password, 'secret');
      expect(config.insecureTls, isFalse);
      expect(config.baseUrl, 'https://router.local');
    });

    test('parses the "--flag=value" form and the insecure-tls flag', () {
      final config = ServerConfig.parse([
        '--host=router.local',
        '--username=admin',
        '--password=secret',
        '--insecure-tls',
      ]);
      expect(config.host, 'router.local');
      expect(config.insecureTls, isTrue);
    });

    test('falls back to environment variables with the default prefix', () {
      final config = ServerConfig.parse(
        const [],
        env: const {
          'TELTONIKA_HOST': 'env.local',
          'TELTONIKA_USERNAME': 'user',
          'TELTONIKA_PASSWORD': 'pass',
          'TELTONIKA_INSECURE_TLS': 'true',
          'TELTONIKA_API_VERSION': '2',
        },
      );
      expect(config.host, 'env.local');
      expect(config.insecureTls, isTrue);
      expect(config.apiVersion, '2');
    });

    test('honours a custom environment prefix', () {
      final config = ServerConfig.parse(
        const [],
        env: const {
          'UNIFI_HOST': 'unifi.local',
          'UNIFI_USERNAME': 'user',
          'UNIFI_PASSWORD': 'pass',
        },
        envPrefix: 'UNIFI',
      );
      expect(config.host, 'unifi.local');
    });

    test('command-line arguments take precedence over the environment', () {
      final config = ServerConfig.parse(
        ['--host', 'arg.local'],
        env: const {
          'TELTONIKA_HOST': 'env.local',
          'TELTONIKA_USERNAME': 'user',
          'TELTONIKA_PASSWORD': 'pass',
        },
      );
      expect(config.host, 'arg.local');
    });

    test('throws FormatException when required fields are missing', () {
      expect(
        () => ServerConfig.parse(['--host', 'only-host']),
        throwsFormatException,
      );
    });

    test('toString redacts the password', () {
      final config = ServerConfig.parse([
        '--host',
        'h',
        '--username',
        'u',
        '--password',
        'topsecret',
      ]);
      expect(config.toString(), isNot(contains('topsecret')));
      expect(config.toString(), contains('***'));
    });

    test('strips a trailing slash and respects an explicit scheme in host', () {
      final config = ServerConfig.parse([
        '--host',
        'http://router.local/',
        '--username',
        'u',
        '--password',
        'p',
      ]);
      expect(config.baseUrl, 'http://router.local');
    });

    test('parses --backup-secret and redacts it in toString', () {
      final config = ServerConfig.parse([
        '--host',
        'h',
        '--username',
        'u',
        '--password',
        'p',
        '--backup-secret',
        'pa55phrase',
      ]);
      expect(config.backupSecret, 'pa55phrase');
      expect(config.toString(), isNot(contains('pa55phrase')));
      expect(config.toString(), contains('***'));
    });

    test('reads the backup secret from the environment', () {
      final config = ServerConfig.parse(
        const [],
        env: const {
          'TELTONIKA_HOST': 'h',
          'TELTONIKA_USERNAME': 'u',
          'TELTONIKA_PASSWORD': 'p',
          'TELTONIKA_BACKUP_SECRET': 'env-phrase',
        },
      );
      expect(config.backupSecret, 'env-phrase');
    });

    test('the backup secret is optional (its absence is non-fatal)', () {
      final config = ServerConfig.parse([
        '--host',
        'h',
        '--username',
        'u',
        '--password',
        'p',
      ]);
      expect(config.backupSecret, isNull);
    });

    test('a --flag followed by another --flag does not consume it', () {
      // `--host` has no value; it must NOT swallow `--username` as its value.
      // host is therefore missing while username is parsed normally.
      try {
        ServerConfig.parse(['--host', '--username', 'admin', '--password', 'p']);
        fail('expected a FormatException for the missing host');
      } on FormatException catch (e) {
        expect(e.message, contains('--host'));
        expect(e.message, isNot(contains('--username')));
      }
    });

    test('--insecure-tls=false stays false', () {
      final config = ServerConfig.parse([
        '--host',
        'h',
        '--username',
        'u',
        '--password',
        'p',
        '--insecure-tls=false',
      ]);
      expect(config.insecureTls, isFalse);
    });

    test('parses --backup-root and shows it (unredacted) in toString', () {
      final config = ServerConfig.parse([
        '--host', 'h',
        '--username', 'u',
        '--password', 'p',
        '--backup-root', '/srv/backups',
      ]);
      expect(config.backupRoot, '/srv/backups');
      expect(config.toString(), contains('backupRoot: /srv/backups'));
    });

    test('reads the backup root from the environment', () {
      final config = ServerConfig.parse(
        const [],
        env: const {
          'TELTONIKA_HOST': 'h',
          'TELTONIKA_USERNAME': 'u',
          'TELTONIKA_PASSWORD': 'p',
          'TELTONIKA_BACKUP_ROOT': '/data/telt',
        },
      );
      expect(config.backupRoot, '/data/telt');
    });

    test('the backup root is optional (its absence is non-fatal)', () {
      final config = ServerConfig.parse([
        '--host', 'h',
        '--username', 'u',
        '--password', 'p',
      ]);
      expect(config.backupRoot, isNull);
    });
  });
}
