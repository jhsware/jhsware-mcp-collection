import 'package:mcp_core/mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('validateFilter', () {
    test('allows empty / whitespace input', () {
      expect(validateFilter('').isAllowed, isTrue);
      expect(validateFilter('   ').isAllowed, isTrue);
    });

    test('allows a plain term', () {
      final v = validateFilter('sshd');
      expect(v.isAllowed, isTrue);
      expect(v.reason, isNull);
    });

    test('allows a field match', () {
      expect(validateFilter('PRIORITY=err').isAllowed, isTrue);
    });

    test('allows a single-quoted term containing an expansion char', () {
      // Inside single quotes no expansion occurs, so this is literal text.
      expect(validateFilter("'\$literal'").isAllowed, isTrue);
    });

    test('rejects command chaining with a reason', () {
      for (final input in ['a; rm', 'a | b', 'a && b', 'a || b']) {
        final v = validateFilter(input);
        expect(v.isAllowed, isFalse, reason: 'should reject "$input"');
        expect(v.reason, isNotNull, reason: 'reason for "$input"');
      }
    });

    test('rejects shell expansion with a reason', () {
      for (final input in [r'$HOME', r'$(whoami)', '`id`', 'a((b']) {
        final v = validateFilter(input);
        expect(v.isAllowed, isFalse, reason: 'should reject "$input"');
        expect(v.reason, isNotNull, reason: 'reason for "$input"');
      }
    });

    test('a backslash inside single quotes does not escape the closing quote', () {
      // POSIX: backslash is literal inside single quotes. The `\` must not
      // consume the following `'`, so the `;` after it is a live chaining
      // operator and the input must be DENIED.
      final v = validateFilter(r"'\'; reboot'");
      expect(v.isAllowed, isFalse, reason: r"'\'; reboot' must be rejected");
      expect(v.reason, contains('chaining'));
    });

    test('a harmless backslash inside single quotes stays allowed', () {
      expect(validateFilter(r"'a\b'").isAllowed, isTrue);
    });

    test('rejects path traversal with a reason', () {
      final v = validateFilter('../etc/passwd');
      expect(v.isAllowed, isFalse);
      expect(v.reason, isNotNull);
    });

    test('toString reflects the outcome', () {
      expect(validateFilter('ok').toString(), contains('allowed'));
      expect(validateFilter('a; b').toString(), contains('denied'));
    });
  });
}
