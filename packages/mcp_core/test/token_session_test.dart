import 'dart:async';

import 'package:mcp_core/mcp_core.dart';
import 'package:test/test.dart';

void main() {
  group('TokenSession', () {
    test('authenticates lazily and caches a valid token', () async {
      var calls = 0;
      final now = DateTime(2026, 1, 1, 12);
      final session = TokenSession(
        () async {
          calls++;
          return AuthResult('tok', expiresAt: now.add(const Duration(hours: 1)));
        },
        now: () => now,
      );

      expect(session.hasValidToken, isFalse);
      expect(await session.token(), 'tok');
      expect(await session.token(), 'tok');
      expect(calls, 1, reason: 'cached token should be reused');
      expect(session.hasValidToken, isTrue);
    });

    test('refreshes when within the refresh window of expiry', () async {
      var calls = 0;
      var current = DateTime(2026, 1, 1, 12);
      final session = TokenSession(
        () async {
          calls++;
          return AuthResult(
            'tok-$calls',
            expiresAt: current.add(const Duration(minutes: 1)),
          );
        },
        refreshWindow: const Duration(seconds: 30),
        now: () => current,
      );

      expect(await session.token(), 'tok-1');
      current = current.add(const Duration(seconds: 40));
      expect(session.hasValidToken, isFalse);
      expect(await session.token(), 'tok-2');
      expect(calls, 2);
    });

    test('treats an expired token as invalid', () async {
      var calls = 0;
      var current = DateTime(2026, 1, 1, 12);
      final session = TokenSession(
        () async {
          calls++;
          return AuthResult(
            'tok-$calls',
            expiresAt: current.add(const Duration(minutes: 5)),
          );
        },
        now: () => current,
      );

      expect(await session.token(), 'tok-1');
      current = current.add(const Duration(minutes: 10));
      expect(await session.token(), 'tok-2');
    });

    test('forceRefresh discards a still-valid token', () async {
      var calls = 0;
      final now = DateTime(2026, 1, 1, 12);
      final session = TokenSession(
        () async {
          calls++;
          return AuthResult('tok-$calls',
              expiresAt: now.add(const Duration(hours: 1)));
        },
        now: () => now,
      );

      expect(await session.token(), 'tok-1');
      expect(await session.token(forceRefresh: true), 'tok-2');
      expect(calls, 2);
    });

    test('invalidate forces re-authentication', () async {
      var calls = 0;
      final now = DateTime(2026, 1, 1, 12);
      final session = TokenSession(
        () async {
          calls++;
          return AuthResult('tok-$calls',
              expiresAt: now.add(const Duration(hours: 1)));
        },
        now: () => now,
      );

      expect(await session.token(), 'tok-1');
      session.invalidate();
      expect(session.hasValidToken, isFalse);
      expect(await session.token(), 'tok-2');
    });

    test('non-expiring tokens stay valid', () async {
      var calls = 0;
      final session = TokenSession(() async {
        calls++;
        return AuthResult('forever');
      });

      expect(await session.token(), 'forever');
      expect(session.hasValidToken, isTrue);
      expect(await session.token(), 'forever');
      expect(calls, 1);
    });

    test('concurrent callers share a single authentication', () async {
      var calls = 0;
      final completer = Completer<AuthResult>();
      final session = TokenSession(() {
        calls++;
        return completer.future;
      });

      final a = session.token();
      final b = session.token();
      completer.complete(AuthResult('shared'));

      expect(await a, 'shared');
      expect(await b, 'shared');
      expect(calls, 1);
    });

    test('AuthResult.withTtl computes expiry from now', () {
      final base = DateTime(2026, 1, 1, 12);
      final result = AuthResult.withTtl('tok', const Duration(minutes: 5),
          now: base);
      expect(result.expiresAt, base.add(const Duration(minutes: 5)));
    });
  });
}
