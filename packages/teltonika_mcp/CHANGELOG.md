# Changelog

## [0.2.0] - Unreleased

### Fixed / Added (2026-07 — verified against the TCR100 API reference 7.14.3 / v1.6.3)
Every remaining `(verify)` REST path was checked against the official
developers.teltonika-networks.com reference for the TCR100 and corrected:
- **`ping`**: `diagnostics/ping` → confirmed `diagnostics/actions/ping` (the
  missing `/actions/` segment caused the HTTP 403).
- **`firmware-status`**: `system/fota/device/status` → confirmed
  `firmware/device/status`, now merged with `firmware/device/updates/status`
  for update availability.
- **`device-status`**: resource usage (memory/CPU/uptime) is a *separate*
  endpoint — now reads both `system/device/status` (identity) and
  `system/device/usage/status` (dynamic), which is why those fields were null.
- **`failover-status`**: `internet/status` → confirmed `failover/status`.
- **`data-usage`**: `mobile/usage` → confirmed `data_usage/{interval}/status`
  (new `interval` arg: day/week/month).
- **`set-data-limit`**: `mobile/data-limit` → confirmed `data_limit/config`.
- **`band-status` / `set-band` / `set-operator`**: the guessed `modems/config`
  does not exist (HTTP 501); band/operator selection is per-SIM config at the
  confirmed `sim_cards/config`. The active band is still read from
  `modems/status`.
- **`scan-operators`**: `modems/network/operators` → confirmed
  `modems/scan/status` (last operator-scan results).
- Confirmed already-correct: `modems/status`, `interfaces/status`,
  `interfaces/config`, `system/actions/reboot`, `events_log/config/system`.

### Added — new operations (from the TCR100 reference)
- **`traceroute`** — `POST diagnostics/actions/traceroute` (read-only route
  trace).
- **`nslookup`** — `POST diagnostics/actions/nslookup` (read-only DNS lookup).
- **`sim-status`** — `GET sim_cards/status` (SIM slot/state/operator/PIN;
  the ICCID is redacted).

### Fixed (2026-07 live TCR100 triage)
- **`uplink-status` picked the wrong interface.** The `interfaces/status`
  response lists every network interface and was reduced with `firstModem`
  (first entry wins), so the operation reported the `guest` bridge (down, no
  WAN IP) while the mobile uplink was up. A WAN-aware selector now scores
  candidates (wan/mob names, area/zone, up state, WAN IP/gateway present) and
### Fixed (2026-07 live TCR100 triage)
- **`uplink-status` picked the wrong interface.** The `interfaces/status`
  response lists every network interface and was reduced with `firstModem`
  (first entry wins), so the operation reported the `guest` bridge (down, no
  WAN IP) while the mobile uplink was up. A WAN-aware selector now scores
  candidates (wan/mob names, area/zone, up state, WAN IP/gateway present) and
  LAN-side bridges can no longer win.
- **`device-status` returned all-null firmware/uptime/memory/CPU.** Grouped
  payloads (e.g. `static`/`dynamic` sub-objects) are now merged flat
  (`flattenDeviceStatus`); candidate keys extended (`firmware_version`,
  `uptime_seconds`); memory usage derived from nested `memory: {total, free}`
  (used percent); CPU from a loadavg-style list (1-minute value).
- **`band-status` degrades instead of failing on HTTP 501/404** from
  `modems/config` (not implemented on TCR100 firmware): it still returns the
  active band from `modems/status` plus a `note`. `set-band`/`set-operator`
  still PUT `modems/config` and remain **(verify)** on this firmware.
- **`system-log` default path** switched from the guessed `system/logs`
  (HTTP 403 on the live device) to the documented `events_log/config/system`
  (Web API fundamentals) — still **(verify)**. New `--log-path` /
  `--ping-path` (`TELTONIKA_LOG_PATH` / `TELTONIKA_PING_PATH`) overrides let
  a live-verification session correct either path without a rebuild.
- **HTTP errors are now actionable.** Tool results include a response-body
  snippet and status-specific guidance (403: wrong path vs missing API user
  group permissions — retry as admin to discriminate; 404/501: endpoint not
  implemented on this firmware). TLS handshake failures surface as a
  connection error with an `--insecure-tls` hint (see mcp_core 0.5.0).

### Fixed / Changed (2026-07 code review)
- **Backup round-trip correctness.** `save-state` now stores only the config
  payload — a `{success, data}` response envelope is stripped via a documented
  `unwrapConfigPayload` — and `restore-state` PUTs that payload back. Both
  resolve the REST path from `ConfigSection.endpoint` (the catalogue is the
  single source of truth) instead of a name-derived `<section>/config`.
- **Confirm model aligned with the router.** `restore-state` is now
  `disruptive: true` + dry-run-exempt (`dry_run: true` previews without
  `confirm`; a real apply is router-gated on `confirm: true`) and appears in
  `disruptiveOperations`; its schema declares `path`/`sections` (shared,
  identical fragments with `save-state`). `set-wifi` is now `disruptive: true`.
- **Optional `--backup-root`** (`/ ${PREFIX}_BACKUP_ROOT`): when set,
  `save-state`/`restore-state` reject any path that does not resolve inside the
  configured directory.
- **`system-log` severity** is now a minimum-severity filter (returns entries at
  or above the requested syslog level; `error`/`warn` aliases; tolerant of
  unknown/absent severities).
- **`set-ping-reboot`** accepts `enabled: false` to disable the watchdog (the
  new `enabled` param is shared identically with `set-wifi`).
- **`signal-sample`** now reuses `mcp_core`'s `clampLimit`/`summarize()` (output
  `{min,max,avg}` unchanged), dropping duplicated local stats logic.
- New **`docs/live-verification-checklist.md`** enumerating every `(verify)` REST
  endpoint in phased, safe-to-run order; linked from the README and design doc.

## [0.1.0] - Unreleased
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
