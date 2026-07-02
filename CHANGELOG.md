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

### Changed / Fixed — 2026-07 code review

A workspace-wide hardening pass landed the 2026-07-02 review findings in
dependency order (`mcp_core` → `netquality_mcp` → `teltonika_mcp` → workspace
polish). See each package's CHANGELOG for details.

- `mcp_core` → **0.5.0**: full-request HTTP timeout + `TimeoutException` →
  `ConnectionFailure` mapping; `OperationRouter.dispatch` catch-all guard;
  schema-collision detection in `register()`; `Operation.dryRunExempt` gating;
  shared `parseFlagArgs` (fixes `--flag --flag` value consumption); filter
  single-quote-backslash fix; surrogate-safe `truncateText`; non-finite-double
  `writeYaml` guard; optional `ServerConfig.backupRoot`.
- `netquality_mcp` → **0.2.0**: prompt `stability-stop` (interruptible sleep);
  frozen elapsed at finish; guarded probe loop (`probe-error` incidents +
  `tick_errors`); bounded `MonitorRegistry`; download stream deadline + 2xx
  status; DoH resolver fallback + query-param merge; IPv6 latency targets; no
  import-time `http.Client` leak; config on `parseFlagArgs`.
- `teltonika_mcp` → **0.2.0**: true backup save→restore round-trip via catalogue
  endpoints (`unwrapConfigPayload`); `restore-state` dry-run-exempt disruptive +
  `set-wifi` disruptive; optional `--backup-root` path scoping; minimum-severity
  log filter; `set-ping-reboot` disable; `signal-sample` reuses `mcp_core` stats;
  new `docs/live-verification-checklist.md`.
- Workspace: `unifi_mcp` bin uses `mcp_core`'s `runStdioServer`; unused root
  `pubspec.yaml` dependencies (`args`, `logging`, `meta`, `path`, `build_runner`)
  pruned. Evaluated (and deferred) migrating from `mcp_dart` to the still-
  experimental official `package:dart_mcp`.
