# Changelog

## [0.1.0] - Unreleased

### Added
- Design document (`docs/teltonika-mcp-design.md`) describing the MCP server for
  a Teltonika TCR100 LTE router via the RutOS REST API.
- `RutosRestClient` (login, bearer-token cache, single 401 re-auth, self-signed
  TLS, `/api/<version>` prefix) built on the shared `mcp_core` package, plus
  typed models (modem status/config, interface config, wireless, data usage,
  failover, device, firmware) and LTE signal-quality ratings.
- 25 `teltonika` operations across eight groups — signal & antenna, band &
  operator, connection mode & WiFi, data/failover/recovery, device &
  diagnostics, a read-only **system log**, **verification / read-back status**,
  and **state backup & restore** — with confirm-gating on disruptive operations
  and read-back after mutations where practical.
- `save-state` / `restore-state` (encrypted, human-readable multi-file YAML
  config backups): `save-state` reads each config section, encrypts sensitive
  leaf values **in place** (per-field AES-GCM under a PBKDF2-derived key via the
  new `mcp_core` `SecretCodec`), leaves already-hashed values as-is, and writes
  `<section>.yaml` + a `manifest.yaml` (KDF salt, verifier, per-file sha256);
  with secrets present but no `--backup-secret` / `TELTONIKA_BACKUP_SECRET` it
  refuses rather than writing plaintext. `restore-state` verifies the manifest
  (verifier + per-file checksum), decrypts, previews under `dry_run`, and
  re-applies sections in a safe order only with `confirm: true`. The backup
  `<section>/config` endpoints are marked **(verify)**.
- `system-log` (read-only): batched/paginated system-log access (lines clamp,
  severity/since/until/grep filters, cursor paging, per-message truncation)
  built on the new `mcp_core` pagination + injection-safe filter helpers; the
  `grep` filter is validated against shell metacharacters. RutOS log
  endpoint/fields marked **(verify)**.
- `modem-status`, `antenna-status`, `uplink-status` (read-only): focused
  read-backs to verify disruptive changes — modem SIM/registration/session
  (identifiers redacted via `mcp_core` `redact()`), per-antenna RSRP balance
  with a fallback to overall metrics, and WAN/uplink delivery. Endpoints/fields
  marked **(verify)**.
- Unit tests (mocked client), golden regression tests (mock RutOS server +
  recorded fixtures) and a full-surface integration test; `dart_test.yaml` with
  `regression`/`integration` tags.

### Changed
- Refactored the server onto `mcp_core`'s `OperationRouter`; the `bin` entry now
  builds a `ServerConfig` from args/env and starts via the shared stdio
  bootstrap.

### Notes
- Several RutOS endpoint paths/fields remain marked **(verify)** pending
  validation against a live TCR100 for the installed firmware; the
  `test/fixtures/` payloads are representative and should be replaced with real
  captures during that verification.
