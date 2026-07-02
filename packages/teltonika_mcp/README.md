# teltonika_mcp

An MCP server for managing and optimising a **Teltonika TCR100** LTE router
through the **RutOS REST API**.

> **Status: implemented.** All 25 operations (including encrypted `save-state` /
> `restore-state` config backup) are implemented on top of the shared
> [`mcp_core`](../mcp_core) package and a typed RutOS REST client, covered by
> unit, golden-regression and integration tests. Several REST endpoint paths are
> still marked **(verify)** in the design doc and should be validated against a
> live TCR100 for the installed firmware (and the representative
> `test/fixtures/` payloads replaced with real captures). See
> [`docs/teltonika-mcp-design.md`](docs/teltonika-mcp-design.md) for the complete
> design, the REST endpoint mapping and the safety model.

## Target setup

The TCR100 is used as a **modem** connected to an external **LTE antenna**, in
**passthrough/bridge mode**, feeding a downstream **UniFi** router that handles
NAT/routing. WiFi on the TCR100 stays enabled — which is why the device is in
RutOS *passthrough* mode rather than full *bridge* mode (full bridge disables
the router's own services). The design document explains the distinction.

## Operations

A single `teltonika` tool dispatches on an `operation` enum:

- **Signal & antenna tuning** — `signal-status`, `signal-sample`, `serving-cell`
- **Band & operator control** — `band-status`, `set-band`, `scan-operators`, `set-operator`
- **Passthrough/bridge & WiFi** — `connection-mode-status`, `set-connection-mode`, `wifi-status`, `set-wifi`
- **Data, failover & recovery** — `data-usage`, `set-data-limit`, `failover-status`, `set-ping-reboot`, `reboot`
- **Device & diagnostics** — `device-status`, `firmware-status`, `ping`
- **System log** — `system-log` (read-only, batched & paginated; lines/severity/since/until/grep/cursor)
- **Verification / read-back** — `modem-status`, `antenna-status`, `uplink-status` (read-only; confirm the effect of disruptive changes)
- **State backup & restore** — `save-state`, `restore-state` (encrypted, human-readable multi-file YAML backups; restore previews with `dry_run` and applies only with `confirm`)

Operations that disrupt the live connection (`set-band`, `set-operator`,
`scan-operators`, `set-connection-mode`, `set-wifi`, `restore-state`, `reboot`)
require `confirm: true`. `restore-state` is dry-run-exempt: `dry_run: true`
previews the plan without `confirm`, while the real apply still requires
`confirm: true`.

`save-state` → (manual factory reset) → `restore-state` is the supported backup
workflow. Sensitive values are encrypted in place with a passphrase from
`--backup-secret` / `TELTONIKA_BACKUP_SECRET`; if secrets are present but no
passphrase is set, `save-state` refuses rather than writing plaintext.

## Configuration

| Setting | CLI flag | Env var | Notes |
| --- | --- | --- | --- |
| Router host | `--host` | `TELTONIKA_HOST` | LAN-side management IP, reachable from the MCP host. |
| Username | `--username` | `TELTONIKA_USERNAME` | RutOS user (default `admin`). |
| Password | `--password` | `TELTONIKA_PASSWORD` | Prefer the env var or a secret store. |
| Allow self-signed TLS | `--insecure-tls` | `TELTONIKA_INSECURE_TLS` | The router presents a self-signed certificate. |
| API version | `--api-version` | `TELTONIKA_API_VERSION` | Pins the `/api/<version>` prefix (default `v1`). |
| Backup secret | `--backup-secret` | `TELTONIKA_BACKUP_SECRET` | Passphrase for `save-state`/`restore-state` per-field encryption. Never logged or written to disk. |
| Backup root | `--backup-root` | `TELTONIKA_BACKUP_ROOT` | Optional. When set, `save-state`/`restore-state` paths must resolve inside this directory. |

Both `--flag value` and `--flag=value` are accepted; credentials are never
logged.

## Running

```bash
TELTONIKA_PASSWORD=… dart run teltonika_mcp --host 192.168.1.1 --username admin
```

## Testing

```bash
dart test                 # everything
dart test -t regression   # golden regression only
dart test -t integration  # full-surface integration only
dart test -x integration  # everything except the e2e suite
```

Per-operation unit tests live in `test/operations/<group>_test.dart` (mocked
client); golden regression tests in `test/operations/<group>_regression_test.dart`
assert `test/golden/*.json` against the recorded `test/fixtures/*.json`; and
`test/integration/full_dispatch_test.dart` exercises all 25 operations. To update
a golden after an intentional output change, re-run the regression test, review
See the [design document](docs/teltonika-mcp-design.md) for the full picture,
and the [live-verification checklist](docs/live-verification-checklist.md) for
confirming the `(verify)` REST endpoints against a real TCR100.
See the [design document](docs/teltonika-mcp-design.md) for the full picture.
