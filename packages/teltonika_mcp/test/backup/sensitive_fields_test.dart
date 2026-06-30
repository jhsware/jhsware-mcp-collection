import 'package:teltonika_mcp/src/backup/sensitive_fields.dart';
import 'package:test/test.dart';

void main() {
  group('isSensitiveKey', () {
    test('flags known secret keys (case-insensitive)', () {
      const keys = [
        'key',
        'wpa_psk',
        'psk',
        'password',
        'passphrase',
        'pin',
        'puk',
        'secret',
        'pre_shared_key',
        'private_key',
        'community',
        'auth_key',
      ];
      for (final key in keys) {
        expect(isSensitiveKey(key), isTrue, reason: key);
        expect(isSensitiveKey(key.toUpperCase()), isTrue, reason: key);
      }
    });

    test('flags compound keys containing a secret token', () {
      expect(isSensitiveKey('wan_password'), isTrue);
      expect(isSensitiveKey('radius_secret'), isTrue);
      expect(isSensitiveKey('ipsec_psk'), isTrue);
      expect(isSensitiveKey('server_private_key'), isTrue);
    });

    test('does not flag ordinary keys', () {
      const keys = [
        'ssid',
        'channel',
        'enabled',
        'hostname',
        'ipaddr',
        'mtu',
        'name',
        'proto',
        'timezone',
      ];
      for (final key in keys) {
        expect(isSensitiveKey(key), isFalse, reason: key);
      }
    });
  });

  group('isHashedValue', () {
    test('detects crypt / bcrypt / argon2 / LDAP prefixes', () {
      const hashed = [
        r'$1$abc$0123456789defghij012345',
        r'$5$rounds=5000$salt$hashhashhash',
        r'$6$salt$longsha512hashvalue....',
        r'$2a$10$abcdefghijklmnopqrstuv',
        r'$2y$10$abcdefghijklmnopqrstuv',
        r'$y$j9T$abcdefg$hijklmnop',
        r'$argon2id$v=19$m=65536,t=3,p=4$salt$hash',
        '{SSHA}abcdef0123456789',
      ];
      for (final value in hashed) {
        expect(isHashedValue(value), isTrue, reason: value);
      }
    });

    test('treats plain secrets / scalars as not hashed', () {
      expect(isHashedValue('hunter2'), isFalse);
      expect(isHashedValue(''), isFalse);
      expect(isHashedValue('1234'), isFalse);
      expect(isHashedValue(r'not$a$hash'), isFalse);
    });
  });

  group('classifyLeaf', () {
    test('encrypts a sensitive, non-hashed string', () {
      expect(
        classifyLeaf(['wireless', 'wpa_psk'], 'hunter2'),
        LeafClassification.encrypt,
      );
    });

    test('keeps an already-hashed sensitive value', () {
      expect(
        classifyLeaf(['system', 'password'], r'$1$salt$hashvalue'),
        LeafClassification.keepHashed,
      );
    });

    test('encrypts a sensitive numeric value (e.g. a PIN)', () {
      expect(classifyLeaf(['mobile', 'pin'], 1234), LeafClassification.encrypt);
      expect(
        classifyLeaf(['mobile', 'pin'], '1234'),
        LeafClassification.encrypt,
      );
    });

    test('leaves a non-sensitive value plain', () {
      expect(
        classifyLeaf(['wireless', 'ssid'], 'Home'),
        LeafClassification.plain,
      );
    });

    test('treats an empty sensitive string as plain (nothing to hide)', () {
      expect(classifyLeaf(['x', 'password'], ''), LeafClassification.plain);
    });
  });
}
