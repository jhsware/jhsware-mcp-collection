import 'package:mcp_core/mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('parseFlagArgs', () {
    test('parses "--flag value" and "--flag=value" scalars', () {
      final scan = parseFlagArgs(['--host', 'router.local', '--user=admin']);
      expect(scan.scalars['host'], 'router.local');
      expect(scan.scalars['user'], 'admin');
      expect(scan.lists, isEmpty);
      expect(scan.booleans, isEmpty);
    });

    test('a --flag followed by another --flag is treated as valueless', () {
      final scan = parseFlagArgs(['--host', '--username', 'admin']);
      expect(scan.scalars.containsKey('host'), isFalse);
      expect(scan.scalars['username'], 'admin');
    });

    test('list flags append every occurrence in order', () {
      final scan = parseFlagArgs(
        ['--doh', 'a', '--doh=b', '--doh', 'c'],
        listFlags: const {'doh'},
      );
      expect(scan.lists['doh'], ['a', 'b', 'c']);
      expect(scan.scalars, isEmpty);
    });

    test('a valueless list flag does not swallow the next flag', () {
      final scan = parseFlagArgs(
        ['--doh', '--other', 'x'],
        listFlags: const {'doh'},
      );
      expect(scan.lists['doh'], anyOf(isNull, isEmpty));
      expect(scan.scalars['other'], 'x');
    });

    test('boolean flags are presence-only and never consume a token', () {
      final scan = parseFlagArgs(
        ['--insecure-tls', 'positional'],
        booleanFlags: const {'insecure-tls'},
      );
      expect(scan.booleans.contains('insecure-tls'), isTrue);
      // "positional" is not a flag and is ignored, not taken as a value.
      expect(scan.scalars, isEmpty);
    });

    test('--bool=false clears the boolean, --bool=true sets it', () {
      expect(
        parseFlagArgs(
          ['--insecure-tls=false'],
          booleanFlags: const {'insecure-tls'},
        ).booleans,
        isNot(contains('insecure-tls')),
      );
      expect(
        parseFlagArgs(
          ['--insecure-tls=true'],
          booleanFlags: const {'insecure-tls'},
        ).booleans,
        contains('insecure-tls'),
      );
    });

    test('last scalar value wins', () {
      final scan = parseFlagArgs(['--host', 'a', '--host', 'b']);
      expect(scan.scalars['host'], 'b');
    });
  });
}
