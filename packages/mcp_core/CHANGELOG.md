# Changelog

## 0.5.0

- Hardening from the 2026-07 code review of the workspace:
- `JsonHttpClient`: a single timeout window now covers both the response
  headers and the body read (`http.Response.fromStream` was previously
  unbounded, so a stalled body could hang forever), and any `TimeoutException`
  in the send path maps to `ConnectionFailure('request timed out ...')` instead
  of escaping as a raw exception.
- `JsonHttpClient`: a TLS failure during the handshake (`HandshakeException` /
  `CertificateException`, typically a self-signed device certificate) now maps
  to `ConnectionFailure` with an actionable `--insecure-tls` /
  `*_INSECURE_TLS` hint instead of escaping as a raw exception (2026-07 live
  TCR100 triage).
- `OperationRouter.dispatch`: wraps every handler in a top-level guard — an
  uncaught handler exception is converted into an `actionableError` naming the
  operation and is never propagated to the MCP host.
- `OperationRouter.register`: detects schema collisions — two operations that
  declare the same parameter name with different `JsonSchema` definitions now
  throw `ArgumentError` at registration. Parameters shared across operations
  (e.g. `path`) must be declared identically by every operation that reads them.
- `Operation.dryRunExempt`: a new flag letting a `disruptive` operation accept a
  `dry_run: true` preview without `confirm` while still appearing in
  `disruptiveOperations` and the generated `confirm` description.
- `parseFlagArgs` (new `flag_args.dart`): a shared `--flag value` / `--flag=value`
  scanner returning scalar, list and boolean flags. Fixes a value-consumption
  bug where a `--flag` immediately followed by another `--flag` swallowed the
  next flag as its value; it is now treated as valueless. `ServerConfig.parse`
  is rewired onto it with unchanged external behaviour.
- `validateFilter`: a backslash inside single quotes is now treated as literal
  (matching POSIX and the existing shell-expansion check), so an input like
  `'\'; reboot'` is correctly rejected as command chaining.
- `truncateText`: never splits a UTF-16 surrogate pair at the cut boundary.
- `writeYaml`: throws `ArgumentError` on non-finite doubles (`NaN`/`Infinity`),
  which have no canonical YAML form `readYaml` could recover — keeping backups
  round-trippable.
- `ServerConfig`: add an optional `backupRoot` (`--backup-root` /
  `${envPrefix}_BACKUP_ROOT`), shown unredacted in `toString` (not a secret), for
  servers that confine backup paths to a directory.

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
