import 'dart:convert';
import 'dart:typed_data';

import 'package:mcp_core/mcp_core.dart';
import 'package:test/test.dart';

void main() {
  // A fixed salt + fixed nonce make encryption deterministic for assertions.
  final salt = List<int>.filled(16, 7);
  Uint8List fixedNonce() => Uint8List.fromList(List<int>.filled(12, 9));

  SecretCodec codec({String passphrase = 'correct horse'}) =>
      SecretCodec(passphrase: passphrase, salt: salt, nonceSource: fixedNonce);

  group('SecretCodec', () {
    test('round-trips a value and emits a self-describing token', () {
      final c = codec();
      final token = c.encrypt('s3cr3t-value');
      expect(SecretCodec.isEncryptedToken(token), isTrue);
      expect(token, startsWith('ENC[v1:'));
      expect(token, endsWith(']'));
      expect(c.decrypt(token), 's3cr3t-value');
    });

    test('is deterministic with an injected salt and nonce', () {
      expect(codec().encrypt('value'), codec().encrypt('value'));
    });

    test('uses a fresh nonce by default so tokens differ', () {
      final c = SecretCodec.generate('pw');
      final t1 = c.encrypt('value');
      final t2 = c.encrypt('value');
      expect(t1, isNot(t2));
      expect(c.decrypt(t1), 'value');
      expect(c.decrypt(t2), 'value');
    });

    test('a wrong passphrase fails to decrypt', () {
      final token = codec(passphrase: 'right').encrypt('value');
      final wrong = SecretCodec(
        passphrase: 'wrong',
        salt: salt,
        nonceSource: fixedNonce,
      );
      expect(() => wrong.decrypt(token), throwsA(isA<SecretCodecException>()));
    });

    test('a tampered token fails authentication', () {
      final c = codec();
      final token = c.encrypt('value');
      final payload = token.substring('ENC[v1:'.length, token.length - 1);
      final bytes = base64.decode(payload);
      bytes[bytes.length - 1] ^= 0xFF; // corrupt the GCM auth tag
      final tampered = 'ENC[v1:${base64.encode(bytes)}]';
      expect(() => c.decrypt(tampered), throwsA(isA<SecretCodecException>()));
    });

    test('malformed tokens throw a clear error', () {
      final c = codec();
      expect(
        () => c.decrypt('not-a-token'),
        throwsA(isA<SecretCodecException>()),
      );
      expect(
        () => c.decrypt('ENC[v1:%%not-base64%%]'),
        throwsA(isA<SecretCodecException>()),
      );
      expect(
        () => c.decrypt('ENC[v1:AAAA]'),
        throwsA(isA<SecretCodecException>()),
      );
    });

    test('verifier detects the right and the wrong passphrase', () {
      final token = codec(passphrase: 'pw-1').verifier();
      final right = SecretCodec(
        passphrase: 'pw-1',
        salt: salt,
        nonceSource: fixedNonce,
      );
      final wrong = SecretCodec(
        passphrase: 'pw-2',
        salt: salt,
        nonceSource: fixedNonce,
      );
      expect(right.matchesVerifier(token), isTrue);
      expect(wrong.matchesVerifier(token), isFalse);
    });

    test('an empty passphrase is rejected', () {
      expect(
        () => SecretCodec(passphrase: '', salt: salt),
        throwsA(isA<SecretCodecException>()),
      );
    });

    test('newSalt returns the documented length and varies', () {
      final s1 = SecretCodec.newSalt();
      final s2 = SecretCodec.newSalt();
      expect(s1.length, SecretCodec.saltLength);
      expect(s1, isNot(s2));
    });

    test('never leaks key material or plaintext', () {
      final c = codec();
      expect(c.toString(), isNot(contains('correct horse')));
      try {
        c.decrypt('ENC[v1:AAAA]');
        fail('expected a SecretCodecException');
      } on SecretCodecException catch (e) {
        expect(e.toString(), isNot(contains('correct horse')));
      }
    });
  });

  group('sha256Hex', () {
    test('matches known vectors', () {
      expect(
        sha256Hex(const <int>[]),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });
  });
}
