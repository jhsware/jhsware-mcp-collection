# Changelog

All notable changes to the **mcp-collection** workspace are documented in this
file. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Initial Dart workspace scaffold for the `mcp-collection` monorepo.
- `mcp_core` package: reusable MCP building blocks — tool-result helpers, an
  `OperationRouter` with confirm-gating, `ServerConfig` arg/env parsing, a JSON
  HTTP client (bearer auth + single 401 re-auth + self-signed TLS + timeout), a
  token-session cache, a stdio bootstrap helper, secret-safe logging,
  pagination/batching helpers, an injection-safe filter validator, and a
  `fake_http` test helper — with unit tests.
- `mcp_core`: `summarize()`/`Stats` numeric summariser (min/max/avg/percentiles/
  stddev/jitter) and an injectable `Clock`/`SystemClock` with a `measure()`
  timing helper, plus a `FakeClock` test double, for metric aggregation and
  deterministic time-controlled tests.
- `mcp_core`: reusable foundations for encrypted, human-readable state backups —
  a passphrase `SecretCodec` (PBKDF2-HMAC-SHA256 + AES-GCM-256) emitting
  `ENC[v1:...]` tokens, a `verifier()`/`sha256Hex` integrity toolkit, canonical
  YAML I/O (`writeYaml`/`readYaml`/`yamlToPlain`), and an optional `backupSecret`
  on `ServerConfig` (`--backup-secret` / `${PREFIX}_BACKUP_SECRET`).
- `teltonika_mcp` package: full implementation of all 25 operations for the
  Teltonika TCR100 (RutOS REST API) on top of `mcp_core`, with unit, golden
  regression and integration tests — including read-only `system-log`
  (batched/paginated), `modem-status` / `antenna-status` / `uplink-status`
  read-backs, and encrypted `save-state` / `restore-state` config backup
  (per-field-encrypted, human-readable multi-file YAML with a verified,
  dry-run-able, confirm-gated restore), all on the single `teltonika` tool.
- `netquality_mcp` package: a connectivity quality/stability MCP server — the
  single `netquality` tool with nine operations: spot mode (`latency`, `dns`,
  `download`, `upload`, `spot-check`) and a background stability monitor
  (`stability-start/status/stop/list`) with intermittent-drop incident detection
  and a stable/marginal/unstable verdict — on a zero-required `NetQualityConfig`
  and an injectable probe layer (`http.Client` + `Clock`), with unit,
  golden-regression and integration tests.
- `unifi_mcp` package: placeholder scaffold so the workspace resolves.
