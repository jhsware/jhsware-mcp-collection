import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Thrown when a secret token cannot be decoded, authenticated or decrypted.
///
/// The message is always secret-free: it never contains the passphrase, key
/// material, or any plaintext.
class SecretCodecException implements Exception {
  /// Creates a [SecretCodecException] with a secret-free [message].
  const SecretCodecException(this.message);

  /// A human-readable, secret-free description of the failure.
  final String message;

  @override
  String toString() => 'SecretCodecException: $message';
}

/// Authenticated, passphrase-based encryption for individual secret values.
///
/// A [SecretCodec] derives a 256-bit key from a passphrase and a salt using
/// PBKDF2-HMAC-SHA256 ([pbkdf2Iterations] iterations) and encrypts strings with
/// AES-GCM-256 using a fresh 96-bit nonce per call. [encrypt] returns a
/// self-describing token of the form `ENC[v1:<base64(nonce|ciphertext|tag)>]`;
/// [decrypt] reverses it and authenticates the ciphertext, throwing a
/// [SecretCodecException] if the token is malformed, was tampered with, or the
/// passphrase/salt are wrong.
///
/// The salt must be persisted alongside the ciphertext (e.g. in a backup
/// manifest) so the same key can be re-derived later; read it from [salt] and
/// mint a fresh one with [SecretCodec.generate] or [SecretCodec.newSalt]. The
/// nonce source is injectable so tests can be made deterministic; production
/// uses a cryptographically secure random source.
///
/// Key material is never logged, returned, or included in [toString].
class SecretCodec {
  /// Creates a codec for the given [passphrase] and [salt].
  ///
  /// [salt] must be the same value used to encrypt the data this codec will
  /// later decrypt. [nonceSource], when provided, returns a 12-byte nonce for
  /// each [encrypt] call; it defaults to a secure random source and should only
  /// be overridden in tests (reusing a nonce across encryptions is insecure).
  factory SecretCodec({
    required String passphrase,
    required List<int> salt,
    Uint8List Function()? nonceSource,
  }) {
    if (passphrase.isEmpty) {
      throw const SecretCodecException('passphrase must not be empty');
    }
    if (salt.isEmpty) {
      throw const SecretCodecException('salt must not be empty');
    }
    return SecretCodec._(
      salt: Uint8List.fromList(salt),
      key: _deriveKey(passphrase, salt),
      nonceSource: nonceSource ?? _secureNonce,
    );
  }

  SecretCodec._({
    required Uint8List salt,
    required Uint8List key,
    required Uint8List Function() nonceSource,
  }) : _salt = salt,
       _key = key,
       _nonceSource = nonceSource;

  /// Creates a codec with a freshly generated random [salt].
  ///
  /// Read [salt] afterwards to persist it; the same salt is required to decrypt
  /// later. [random] defaults to [Random.secure].
  factory SecretCodec.generate(String passphrase, {Random? random}) =>
      SecretCodec(passphrase: passphrase, salt: newSalt(random));

  /// The PBKDF2 iteration count used for key derivation.
  static const int pbkdf2Iterations = 200000;

  /// The salt length, in bytes, produced by [newSalt].
  static const int saltLength = 16;

  static const int _nonceLength = 12;
  static const int _macBits = 128;

  static const String _tokenPrefix = 'ENC[v1:';
  static const String _tokenSuffix = ']';
  static const String _verifierMarker = 'mcp_core:secret-codec:v1';

  static final Uint8List _emptyAad = Uint8List(0);

  final Uint8List _salt;
  final Uint8List _key;
  final Uint8List Function() _nonceSource;

  /// The salt used to derive this codec's key (a defensive copy).
  ///
  /// Persist this next to the ciphertext so the key can be re-derived.
  List<int> get salt => Uint8List.fromList(_salt);

  /// Encrypts [plaintext], returning an `ENC[v1:...]` token.
  String encrypt(String plaintext) {
    final nonce = _nonceSource();
    if (nonce.length != _nonceLength) {
      throw const SecretCodecException('nonce source must return 12 bytes');
    }
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(KeyParameter(_key), _macBits, nonce, _emptyAad),
      );
    final body = cipher.process(Uint8List.fromList(utf8.encode(plaintext)));
    final envelope = Uint8List(nonce.length + body.length)
      ..setRange(0, nonce.length, nonce)
      ..setRange(nonce.length, nonce.length + body.length, body);
    return '$_tokenPrefix${base64.encode(envelope)}$_tokenSuffix';
  }

  /// Decrypts an `ENC[v1:...]` [token] produced by [encrypt].
  ///
  /// Throws a [SecretCodecException] (with a secret-free message) if the token
  /// is malformed, has been tampered with, or the passphrase/salt are wrong.
  String decrypt(String token) {
    final envelope = _decodeEnvelope(token);
    if (envelope.length <= _nonceLength) {
      throw const SecretCodecException(
        'encrypted token is too short to be valid',
      );
    }
    final nonce = Uint8List.sublistView(envelope, 0, _nonceLength);
    final body = Uint8List.sublistView(envelope, _nonceLength);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(KeyParameter(_key), _macBits, nonce, _emptyAad),
      );
    try {
      final plain = cipher.process(Uint8List.fromList(body));
      return utf8.decode(plain);
    } catch (_) {
      throw const SecretCodecException(
        'failed to decrypt: wrong passphrase or corrupted data',
      );
    }
  }

  /// A token over a fixed known marker, for detecting a wrong passphrase.
  ///
  /// Persist the returned token (and [salt]); later, reconstruct a codec with a
  /// candidate passphrase and call [matchesVerifier] to check it before doing
  /// any real decryption work.
  String verifier() => encrypt(_verifierMarker);

  /// Whether [token] (from [verifier]) decrypts to the expected marker.
  ///
  /// Returns `false` for a wrong passphrase or a malformed/tampered token
  /// instead of throwing.
  bool matchesVerifier(String token) {
    try {
      return decrypt(token) == _verifierMarker;
    } catch (_) {
      return false;
    }
  }

  /// Whether [value] has the shape of an `ENC[v1:...]` token.
  static bool isEncryptedToken(String value) =>
      value.startsWith(_tokenPrefix) && value.endsWith(_tokenSuffix);

  /// Generates a fresh random salt of [saltLength] bytes.
  ///
  /// [random] defaults to [Random.secure]; inject a seeded [Random] in tests.
  static List<int> newSalt([Random? random]) {
    final rnd = random ?? Random.secure();
    return List<int>.generate(saltLength, (_) => rnd.nextInt(256));
  }

  Uint8List _decodeEnvelope(String token) {
    if (!isEncryptedToken(token)) {
      throw const SecretCodecException('not a valid ENC[v1:...] token');
    }
    final payload = token.substring(
      _tokenPrefix.length,
      token.length - _tokenSuffix.length,
    );
    try {
      return Uint8List.fromList(base64.decode(payload));
    } catch (_) {
      throw const SecretCodecException(
        'encrypted token has an invalid base64 payload',
      );
    }
  }

  static Uint8List _deriveKey(String passphrase, List<int> salt) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(Uint8List.fromList(salt), pbkdf2Iterations, 32));
    return derivator.process(Uint8List.fromList(utf8.encode(passphrase)));
  }

  static Uint8List _secureNonce() {
    final rnd = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(_nonceLength, (_) => rnd.nextInt(256)),
    );
  }

  /// Never leaks key material or the salt.
  @override
  String toString() => 'SecretCodec(aes-gcm-256, pbkdf2:$pbkdf2Iterations)';
}

/// Returns the lowercase hex-encoded SHA-256 digest of [bytes].
///
/// Used for per-file integrity checks in backups.
String sha256Hex(List<int> bytes) {
  final digest = SHA256Digest().process(Uint8List.fromList(bytes));
  final sb = StringBuffer();
  for (final b in digest) {
    sb.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}
