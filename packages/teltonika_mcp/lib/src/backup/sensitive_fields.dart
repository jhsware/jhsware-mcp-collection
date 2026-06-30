/// RutOS-specific classification of configuration leaf values for backups.
///
/// The rule for `save-state`/`restore-state` (user-confirmed):
/// * a **sensitive** leaf (its key names a secret) whose value is **not**
///   already a one-way hash is encrypted in place;
/// * a sensitive leaf whose value is already a one-way hash/crypt string is
///   left as-is — it is not reversible, so there is nothing to gain by
///   encrypting it;
/// * every other leaf is stored as plain text.
library;

/// Keys (compared case-insensitively) whose leaf values are treated as secrets.
const Set<String> _sensitiveKeys = {
  'key',
  'keys',
  'wpa_psk',
  'psk',
  'password',
  'passwd',
  'passphrase',
  'pin',
  'puk',
  'secret',
  'pre_shared_key',
  'preshared_key',
  'private_key',
  'privatekey',
  'community',
  'auth_key',
  'auth_pass',
  'priv_key',
  'priv_pass',
  'token',
  'client_secret',
};

/// Substrings (case-insensitive) that mark a key as sensitive even when it is
/// not an exact match, e.g. `wan_password`, `radius_secret`, `ipsec_psk`.
const List<String> _sensitiveKeySubstrings = [
  'password',
  'passphrase',
  'secret',
  'psk',
  'private_key',
];

/// Whether [key] names a sensitive (secret) leaf value.
bool isSensitiveKey(String key) {
  final lower = key.toLowerCase();
  if (_sensitiveKeys.contains(lower)) return true;
  for (final needle in _sensitiveKeySubstrings) {
    if (lower.contains(needle)) return true;
  }
  return false;
}

/// Whether [value] is already a one-way hash / crypt string (so it should be
/// kept verbatim rather than encrypted).
///
/// Recognises the common Unix `crypt(3)` `$id$…` forms — MD5 (`$1$`), bcrypt
/// (`$2a$`/`$2b$`/`$2x$`/`$2y$`), SHA-256 (`$5$`), SHA-512 (`$6$`), yescrypt
/// (`$7$`/`$y$`) and Argon2 (`$argon2…$`) — plus LDAP-style `{SSHA}`/`{SHA}`
/// prefixes.
bool isHashedValue(String value) {
  final v = value.trim();
  if (v.isEmpty) return false;
  if (RegExp(r'^\$(1|2[abxy]?|5|6|7|y|argon2(id|i|d)?)\$').hasMatch(v)) {
    return true;
  }
  if (RegExp(
    r'^\{(ssha|sha|smd5|md5|crypt)\}',
    caseSensitive: false,
  ).hasMatch(v)) {
    return true;
  }
  return false;
}

/// How a configuration leaf value should be handled in a backup.
enum LeafClassification {
  /// A secret that must be encrypted in place before being written.
  encrypt,

  /// A secret that is already a one-way hash; store it verbatim.
  keepHashed,

  /// A non-secret value; store it verbatim.
  plain,
}

/// Classifies a leaf [value] at [path] (the chain of map keys leading to it,
/// the last of which is the value's own key).
///
/// Only non-empty scalar secrets are encrypted: a sensitive string is encrypted
/// unless it is already hashed (then [LeafClassification.keepHashed]); a
/// sensitive number (e.g. a numeric PIN) is encrypted (the caller stringifies
/// it); everything else — including non-sensitive keys, empty strings, booleans
/// and nested containers — is [LeafClassification.plain].
LeafClassification classifyLeaf(List<String> path, Object? value) {
  final key = path.isEmpty ? '' : path.last;
  if (!isSensitiveKey(key)) return LeafClassification.plain;
  if (value is String) {
    if (value.isEmpty) return LeafClassification.plain;
    return isHashedValue(value)
        ? LeafClassification.keepHashed
        : LeafClassification.encrypt;
  }
  if (value is num) return LeafClassification.encrypt;
  return LeafClassification.plain;
}
