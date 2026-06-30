# Changelog

## 0.4.0

- Add `SecretCodec`: passphrase-based authenticated encryption (PBKDF2-HMAC-
  SHA256 key derivation + AES-GCM-256) for individual secret values, emitting
  self-describing `ENC[v1:<base64(nonce|ciphertext|tag)>]` tokens. Includes an
  injectable salt/nonce source for deterministic tests, a `newSalt()` generator,
  a known-marker `verifier()`/`matchesVerifier()` for passphrase pre-checks, and
  a `sha256Hex` digest helper for per-file integrity checks. Implemented with
  `pointycastle` (chosen over `package:cryptography` because the codec exposes a
  synchronous `encrypt`/`decrypt` API).
- Add canonical YAML I/O (`writeYaml`/`readYaml`/`yamlToPlain`): a deterministic
  block-style emitter (sorted map keys, conservative quoting of reserved words,
  numeric-looking strings and `ENC[...]` tokens) plus parse-to-plain helpers, so
  backups are human-readable, diffable and round-trippable.
- `ServerConfig`: add an optional `backupSecret` (`--backup-secret` /
  `${envPrefix}_BACKUP_SECRET`), redacted in `toString()`. Existing required
  host/username/password parsing and behaviour are unchanged.
- New dependencies: `pointycastle` and `yaml`.

## 0.3.0

- Add `summarize()`/`Stats`: a reusable numeric-series summary (count, min,
  max, avg, nearest-rank `p50`/`p95`, population stddev and consecutive-sample
  jitter). An empty series yields `Stats.empty()` rather than throwing.
  Generalises the inlined `_stats` from `teltonika_mcp`'s `signal-sample`.
- Add an injectable `Clock` (wall-clock `now()` + monotonic `elapsed`),
  `SystemClock`, and a `measure()` timing helper. A deterministic `FakeClock`
  test double is exported from `package:mcp_core/testing.dart`.

## 0.2.0

- Add pagination/batching helpers (`clampLimit`, `truncateText`,
  `computeNextOffset`, `paginationMeta`, `paginatedJsonResult`) for
  context-safe, paginated high-volume reads.
- Add `validateFilter` (filter safety): quote-aware rejection of command
  chaining, shell expansion and path traversal in user-supplied filter/grep
  strings, before they reach an external command.

## 0.1.0

- Initial release: tool-result helpers, `OperationRouter` with confirm-gating,
  `ServerConfig` arg/env parsing, `JsonHttpClient`, `TokenSession`, stdio
  bootstrap, secret-safe logging, and a `fake_http` test helper.
