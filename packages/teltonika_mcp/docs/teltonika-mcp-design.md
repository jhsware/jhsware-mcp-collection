# Teltonika TCR100 MCP Server — Design

**Package:** `teltonika_mcp` (part of the `mcp-collection` Dart workspace)
**Status:** Implemented — all 25 operations (incl. encrypted `save-state` / `restore-state` config backup) built on the shared `mcp_core` package and a typed RutOS REST client, with unit + regression + integration tests. Several REST endpoints remain **(verify)** pending live-device validation.
**Target device:** Teltonika **TCR100** (RutOS), used as an LTE modem
**Control surface:** RutOS **REST API** (firmware 7.x) — *REST only by design choice*

---

## 1. Purpose

Provide a Model Context Protocol (MCP) server that lets an assistant **monitor,
manage and optimise** a Teltonika TCR100 that serves as the internet uplink for
a home/office network. The emphasis is on the things that actually matter for
this deployment:

1. **LTE signal & antenna tuning** — read live signal metrics so the external
   antenna can be aimed and the install validated.
2. **Band & operator control** — lock LTE bands / choose an operator for a more
   stable or faster connection.
3. **Passthrough/bridge mode & WiFi** — manage how the public IP is handed to
   the downstream UniFi router, and keep the on-board WiFi configurable.
4. **Data usage, failover & recovery** — track mobile data, configure
   auto-recovery (ping-reboot), and reboot the device remotely.

The server is read-mostly: status/inspection operations are always safe, and the
small number of operations that disrupt connectivity are gated behind an explicit
confirmation flag (see [§8](#8-safety--confirmation-model)).

---

## 2. Target setup and topology

```
            ┌──────────────┐        passthrough / bridge          ┌──────────────┐
  LTE  )))  │  TCR100      │  ───────────────────────────────▶    │  UniFi       │  ───▶  LAN / WiFi
 antenna    │  (RutOS)     │   public IP handed to UniFi WAN       │  router/GW   │        clients
            │  modem+WiFi  │                                       │  (NAT/route) │
            └──────┬───────┘                                       └──────────────┘
                   │ LAN mgmt IP (e.g. 192.168.1.1)
                   ▼
            teltonika_mcp  ──── HTTPS REST ────▶ TCR100 /api
            (MCP server reaches the router on its LAN-side management IP)
```

The TCR100 is a compact consumer LTE (Cat-class) router running RutOS with
802.11ac WiFi. In this deployment it is used as a **modem**: an external LTE
antenna is attached, and the cellular uplink is forwarded to a **UniFi** router
that performs NAT/routing for the LAN.

### 2.1 "Bridge" vs "Passthrough" — an important clarification

RutOS offers three mobile **connection modes**. The user's description — *"bridge
mode, but it still works as a router when WiFi is on"* — actually corresponds to
**Passthrough**, not full Bridge:

| Mode | Public IP given to UniFi | Router keeps its own services (WiFi, firewall, WebUI/API on LAN) | Typical use |
| --- | --- | --- | --- |
| **NAT** | No (UniFi gets a private IP, double-NAT) | Yes | Simple, but double-NAT |
| **Passthrough** | Yes (to a chosen MAC via DHCP) | **Yes** — WiFi & router services stay up | **This deployment** |
| **Bridge** | Yes (modem bridged to LAN) | No — most router features incl. WiFi are disabled | Pure modem |

Because WiFi continues to work, the device is in **Passthrough**. This matters
for the MCP for two reasons:

- The MCP must reach the router on its **LAN management IP** (e.g. `192.168.1.1`),
  since in passthrough/bridge the mobile/WAN interface no longer holds a usable
  management address. The MCP host therefore needs a route to that LAN IP (for
  example a static route on the UniFi side, or a dedicated management link).
- `set-connection-mode` must distinguish the three modes and, for
  passthrough/bridge, accept the **target MAC** (the UniFi router's WAN MAC) that
  should receive the public IP.

---

## 3. The RutOS REST API (firmware 7.x)

Endpoint paths in this section marked **(verify)** are best-guesses that have not
yet been confirmed against a live TCR100. The
[live-verification checklist](live-verification-checklist.md) enumerates every
`(verify)` endpoint with a safe, phased procedure for confirming it. Backup
sections are resolved from a single source of truth — the
`ConfigSection.endpoint` catalogue in `backup/config_sections.dart` — which the
REST client's `getConfig`/`putConfig` use directly.

The TCR100 exposes a RESTful HTTP API on the device itself. Key properties used
by this design:

- **Transport:** HTTPS to the router, e.g. `https://<router>/api/...`. The
  router uses a **self-signed certificate**, so the client needs an
  "allow self-signed / pin certificate" option.
- **Verbs & format:** standard `GET`/`POST`/`PUT`/`DELETE` with JSON bodies and
  JSON responses.
- **Versioning:** endpoints may be prefixed with `/api/v1/…` to pin a version
  (e.g. `/api/v1/system/device/status`). The MCP pins a version it has been
  tested against.
- **Resource shape:** most functional areas expose a `…/status` resource
  (runtime, read-only) and a `…/config` resource (UCI-backed settings,
  read/write). Mutating a `…/config` resource applies the change on success;
  some changes trigger a service reload and a brief disruption.

### 3.1 Authentication & token lifecycle

```
POST /api/login            { "username": "...", "password": "..." }
  → 200 { "success": true, "data": { "token": "<JWT>", "expires": 299, ... } }
```

- The returned **token** is sent on every subsequent request as
  `Authorization: Bearer <token>`.
- The token **expires after ~5 minutes (300 s)**. After expiry the API returns
  an auth error and the client must log in again.
- `POST /api/logout` invalidates the token; `GET /api/session/status` reports
  session validity.

**MCP handling:** the server authenticates lazily on first use, caches the token
together with its expiry, refreshes ~30 s before expiry, and transparently
re-authenticates on a `401`/expired response (one retry). Requests are
serialised per device to avoid racing the short-lived session.

### 3.2 Error model

REST errors carry an HTTP status plus a JSON error body. The MCP maps these to
**actionable** tool results (problem + suggestion), mirroring the style used by
the other servers in this workspace, e.g. *"Authentication failed — check
`TELTONIKA_PASSWORD`, or whether the account is locked after repeated failures."*

> **Verification note.** Teltonika's developer portal
> (`https://developers.teltonika-networks.com`) is a JavaScript single-page app
> and is **device- and firmware-versioned**. The authentication flow, the
> `/api/v1` prefix and `…/status` vs `…/config` model are confirmed; **exact
> sub-paths and JSON field names below should be validated against the live
> device** (its own `https://<router>/api` reference / OpenAPI for the installed
> firmware) before the handlers are implemented. Endpoints that are not yet
> verified against the device are marked **(verify)**.

---

## 4. MCP server architecture

Following the convention of the other servers in this workspace (and
`jhsware-code`'s `apple_mail_mcp`), the server exposes **one tool** with an
`operation` enum that dispatches to per-operation handlers.

```
bin/teltonika_mcp.dart      stdio entry point; parses connection settings
lib/teltonika_mcp.dart      public library (exports createTeltonikaServer)
lib/src/server.dart         McpServer + `teltonika` tool + operation dispatch
lib/src/rest_client.dart    RutOS REST client: login, token cache, request/retry, TLS
lib/src/operations/…        one file per capability group (signal, band, mode, data…)
lib/src/model/…             typed parsing of status/config payloads
```

- **Single tool, `operation` enum.** One `teltonika` tool keeps the surface
  small and self-describing; each operation declares only the parameters it uses.
- **REST client.** Owns the base URL, credentials, TLS policy and the token
  cache; exposes `get/post/put` helpers that inject the bearer token and handle
  re-auth.
- **Typed models.** Status payloads are parsed into small Dart models so output
  is normalised (e.g. consistent signal units) regardless of firmware quirks.
- **Stateless operations.** Each call is independent; no long-lived background
  sessions are required (unlike the email server's batched jobs), though
  `signal-sample` performs a short bounded poll loop.

> **One tool, many operations — a deliberate choice.** All capabilities live on
> the single `teltonika` tool via `mcp_core`'s `OperationRouter`; capability
> groups return `List<Operation>` merged in `_buildOperations`, so adding an
> operation never adds a tool. The nix-infra-machine MCP takes the opposite
> approach (separate `remote-command`, `journalctl`, `systemctl`,
> `system-stats` tools); that multi-tool layout was **deliberately not adopted**
> here. Only its journalctl-style batched/paginated output and read-only filter
> validation were borrowed for `system-log` (see
> [§5.6](#56-system-log-diagnostics) and [§8](#8-safety--confirmation-model)).


### 4.1 Configuration & credentials

| Setting | CLI flag | Env var | Default | Notes |
| --- | --- | --- | --- | --- |
| Router host/IP | `--host` | `TELTONIKA_HOST` | — | LAN-side management IP reachable from the MCP host |
| Username | `--username` | `TELTONIKA_USERNAME` | `admin` | Prefer a dedicated least-privilege API user |
| Password | `--password` | `TELTONIKA_PASSWORD` | — | Prefer the env var / a secret store over CLI |
| Allow self-signed TLS | `--insecure-tls` | `TELTONIKA_INSECURE_TLS` | `false` | Router cert is self-signed; ideally pin it instead |
| API version | `--api-version` | `TELTONIKA_API_VERSION` | `v1` | Pins the `/api/<version>` prefix |
| Backup secret | `--backup-secret` | `TELTONIKA_BACKUP_SECRET` | — | Passphrase for `save-state` / `restore-state` per-field encryption; required when a backup contains secrets. Never logged or written to disk |
| Backup root | `--backup-root` | `TELTONIKA_BACKUP_ROOT` | — | Optional. When set, `save-state` / `restore-state` paths must resolve inside this directory (else an actionable error). Not a secret |

Credentials are never logged. The recommended deployment uses a **dedicated
RutOS user** scoped to the needed API groups rather than the primary `admin`
account.

---

## 5. Operation catalogue

A single `teltonika` tool; `operation` selects the action. Endpoints use the
`/api/<version>` prefix (omitted below for brevity). **(verify)** marks paths to
confirm against the device.

### 5.1 Signal & antenna tuning

| Operation | Method · Endpoint | Params | Returns |
| --- | --- | --- | --- |
| `signal-status` | `GET /modems/status` → first modem, or `GET /modems/{id}/status` **(verify)** | `modem_id?` | RSSI, RSRP, RSRQ, SINR, network type (e.g. *4G (LTE)*), operator, operator state, connection state, band, cell ID — plus a derived **quality rating** per metric |
| `signal-sample` | repeated `GET /modems/status` | `samples=5`, `interval_ms=1000` | a short time series of RSRP/RSRQ/SINR/RSSI with min/max/avg — for **live antenna aiming** |
| `serving-cell` | `GET /modems/{id}/status` (cell fields) **(verify)** | `modem_id?` | serving cell: cell ID, PCI/EARFCN if exposed, TAC/LAC, band, MCC/MNC — for identifying/locking to a tower |

`signal-status` is the workhorse for **antenna optimisation**: it normalises the
metrics and rates each against the thresholds in [§6](#6-signal-quality-reference)
so the assistant can say "RSRP is *fair*, try re-aiming" rather than dumping raw
numbers. `signal-sample` turns this into a feedback loop while the antenna is
physically adjusted.

### 5.2 Band & operator control

| Operation | Method · Endpoint | Params | Returns / effect |
| --- | --- | --- | --- |
| `band-status` | `GET /modems/{id}/config` + `…/status` **(verify)** | `modem_id?` | current band-selection mode (auto/manual), locked bands, and the band currently in use |
| `set-band` ⚠ | `PUT /modems/{id}/config` (band fields) **(verify)** | `bands="B3,B7,B20"` or `"auto"`, `confirm` | locks the module to the given LTE band(s), or clears the lock |
| `scan-operators` ⚠ | `GET /modems/{id}/network/operators` (scan) **(verify)** | `modem_id?`, `confirm` | list of visible operators (name, code, status). **Drops the connection** for the duration of the scan |
| `set-operator` ⚠ | `PUT /modems/{id}/config` (operator fields) **(verify)** | `operator_code` (MCC+MNC) or `"auto"`, `confirm` | sets manual/automatic operator selection |

Band locking is the main **throughput/stability lever** for a fixed antenna:
once the best-performing band for the install is known, locking to it avoids the
modem wandering onto a weaker band. All four are connection-affecting and require
`confirm: true`.

### 5.3 Passthrough / bridge mode & WiFi

| Operation | Method · Endpoint | Params | Returns / effect |
| --- | --- | --- | --- |
| `connection-mode-status` | `GET /interfaces/config` / `GET /modems/{id}/config` **(verify)** | — | current mobile mode (NAT / Bridge / Passthrough) and, if set, the target MAC receiving the public IP |
| `set-connection-mode` ⚠ | `PUT /interfaces/config/{mobile}` **(verify)** | `mode` = `nat`\|`bridge`\|`passthrough`, `mac?`, `confirm` | switches mode; for bridge/passthrough sets the downstream **UniFi WAN MAC**. Re-negotiates the WAN — brief outage |
| `wifi-status` | `GET /wireless/devices/status`, `GET /wireless/interfaces/config` **(verify)** | — | radios (2.4/5 GHz), SSIDs, enabled state, channel, clients |
| `set-wifi` | `PUT /wireless/...` **(verify)** | `radio` = `2g`\|`5g`\|`all`, `enabled?`, `ssid?`, `password?` | enable/disable a radio or change SSID/password |

`set-connection-mode` encodes the NAT/Bridge/Passthrough distinction from
[§2.1](#21-bridge-vs-passthrough--an-important-clarification). `set-wifi` keeps
the on-board WiFi useful (e.g. a maintenance SSID) even though UniFi serves the
main WLAN.

### 5.4 Data usage, failover & recovery

| Operation | Method · Endpoint | Params | Returns / effect |
| --- | --- | --- | --- |
| `data-usage` | `GET /mobile/...` data usage **(verify)** | `period?` | data sent/received for the current period (and per-SIM totals) |
| `set-data-limit` | `PUT /mobile/...` data-limit config **(verify)** | `limit_mb`, `warning_percent=80` | monthly cap + warning threshold (`0` disables) |
| `failover-status` | `GET /internet/status` / mwan **(verify)** | — | uplink/failover state, connection uptime, current default route |
| `set-ping-reboot` | `PUT /ping_reboot/config` **(verify)** | `host=8.8.8.8`, interval/retries | configures **auto-recovery**: reboot if the link fails health checks |
| `reboot` ⚠ | `POST /system/actions/reboot` **(verify)** | `confirm` | reboots the device (full outage until it comes back) |

For an LTE-as-primary-uplink install, **`set-ping-reboot` is the key resilience
feature**: if the modem wedges, the router reboots itself instead of needing a
manual power-cycle. `data-usage` / `set-data-limit` protect a metered SIM.

### 5.5 Device & diagnostics

| Operation | Method · Endpoint | Params | Returns |
| --- | --- | --- | --- |
| `device-status` | `GET /system/device/status` *(confirmed)* | — | model, firmware, serial, uptime, memory/CPU |
| `firmware-status` | `GET /system/fota/device/status` **(verify)** | — | installed firmware + whether an update is available |
| `ping` | `POST /...` diagnostics ping **(verify)** | `host=8.8.8.8` | reachability/RTT from the router itself |

### 5.6 System log (diagnostics)

| Operation | Method · Endpoint | Params | Returns |
| --- | --- | --- | --- |
| `system-log` | `GET /system/logs` **(verify)** | `lines=100` (≤1000), `severity?`, `since?`, `until?`, `grep?`, `cursor?`, `newest_first=true` | recent system-log entries `[{timestamp, severity, source, message}]` plus page metadata (`returned`, `truncated`, `next_cursor`) |

`system-log` is **read-only** and the assistant's window into *why* a change
behaved as it did (e.g. why a band lock dropped the link). Output is **batched
and paginated** so a noisy log never floods context: `lines` is clamped, long
messages are truncated, and severity/time/grep filters plus a `cursor` narrow
and page through history. The filter params mirror `journalctl` (the
nix-infra-machine `journalctl` tool is the design reference); see
[§8](#8-safety--confirmation-model) for the read-only filter-safety model. The
RutOS log endpoint/fields are **(verify)**.

### 5.7 Verification / read-back status

| Operation | Method · Endpoint | Params | Returns |
| --- | --- | --- | --- |
| `modem-status` | `GET /modems/status` → first modem **(verify)** | — | SIM / registration / connection state, network type, operator + state, APN, assigned WAN IP, data-session uptime. IMEI/ICCID/IMSI **redacted**. The read-back for `set-operator` / `set-band` |
| `antenna-status` | `GET /modems/status` (per-antenna RSRP) **(verify)** | — | per-antenna main/aux RSRP with delta + balance and quality ratings; falls back to overall RSRP/SINR when per-antenna fields aren't exposed. For verifying the external-antenna aim/connection |
| `uplink-status` | `GET /interfaces/status` (or `/internet/status`) **(verify)** | — | active uplink interface, connection state, WAN IP, gateway, DNS, uptime, default route, rx/tx counters. The read-back for `set-connection-mode` / `reboot`; complements `failover-status` |

These three are **read-only** and exist so the assistant can confirm the effect
of a disruptive change (the [§8](#8-safety--confirmation-model) read-back
model): after `set-operator`/`set-band` check `modem-status` (and
`antenna-status` for aim), and after `set-connection-mode`/`reboot` check
`uplink-status`. They reuse the [§6](#6-signal-quality-reference) signal-quality
ratings where relevant; all endpoints/fields are **(verify)**.

### 5.8 State backup & restore

| Operation | Method · Endpoint | Params | Returns / effect |
| --- | --- | --- | --- |
| `save-state` | `GET <section>/config` per section **(verify)** | `path`, `sections?`, `overwrite?`, `label?` | writes an encrypted, human-readable multi-file YAML backup of the configuration to a folder on the **MCP host**. Read-only on the device |
| `restore-state` ⚠(in-handler) | `PUT <section>/config` per section **(verify)** | `path`, `sections?`, `dry_run?`, `confirm` | verifies + decrypts a backup folder and re-applies it in a safe order. `dry_run` previews; the real apply needs `confirm: true` |

These two operations support a **backup → (manual) factory reset → restore**
workflow. `save-state` only reads from the device; `restore-state` rewrites live
config and is gated as described in [§8](#8-safety--confirmation-model).

**On-disk layout.** A backup is a folder of one `<section>.yaml` per logical
config section (`system`, `network`, `wireless`, `firewall`, `mobile`, …; see
the catalogue in `lib/src/backup/config_sections.dart`, all endpoints
**(verify)**) plus a `manifest.yaml`. The YAML is canonical and diffable (sorted
keys, block style) via `mcp_core`'s `writeYaml`.

**Per-field encryption.** Only **sensitive leaf values** (keys such as
`password`, `wpa_psk`, `psk`, `key`, `pin`, `secret`, `private_key`, …) are
encrypted, **in place**, so the surrounding YAML stays readable. Each is
replaced by an `ENC[v1:<base64(nonce|ciphertext|tag)>]` token from `mcp_core`'s
`SecretCodec` — **AES-GCM-256** with a fresh 96-bit nonce, under a key derived
from the backup passphrase via **PBKDF2-HMAC-SHA256** (200k iterations) and a
random per-backup salt. Values already stored as one-way hashes
(`$1$`/`$5$`/`$6$`/`$2y$`/… crypt, or `{SSHA}`) are recognised and left **as-is**
— there is nothing to protect by re-encrypting a non-reversible hash.

**Refuse-without-key.** The passphrase is supplied out-of-band via
`--backup-secret` / `TELTONIKA_BACKUP_SECRET`
(see [§4.1](#41-configuration--credentials)). If a configuration contains
sensitive plaintext but no passphrase is configured, `save-state` **refuses and
writes nothing** rather than persisting plaintext secrets.

**Manifest.** `manifest.yaml` records `schema_version`, `created_at`, redacted
`device` info, `api_version`, an `encryption` block (`mode: per-field`, KDF
algorithm + iterations, base64 **salt**, and a known-marker **verifier** token —
never any key material), and a `files` list with each section file's `sha256`
and `encrypted_field_count`.

**Restore: verify → decrypt → apply.** `restore-state` loads the manifest,
checks `schema_version`, validates the passphrase against the **verifier** (a
wrong or missing passphrase fails fast with a secret-free error), and verifies
each file's **sha256** — a mismatch aborts **before any device write**. It then
decrypts the `ENC[...]` tokens in place and, unless `dry_run: true`, `PUT`s each
section back via `<section>/config` in the catalogue's `restoreRank` order
(foundational sections first; `network`/`mobile`/`firewall` last). A partial
failure reports which sections succeeded and which failed; decrypted secrets are
never echoed in the result.

---

## 6. Signal quality reference

`signal-status` / `signal-sample` rate each metric so the assistant can give
plain-language guidance while aiming the antenna. Thresholds below follow common
LTE guidance and Teltonika's *Mobile Signal Strength Recommendations*; treat the
boundaries as approximate.

| Metric | Meaning | Excellent | Good | Fair | Poor |
| --- | --- | --- | --- | --- | --- |
| **RSRP** (dBm) | reference signal power — primary aiming metric | ≥ −90 | −90 … −105 | −105 … −115 | < −115 |
| **RSRQ** (dB) | reference signal quality | ≥ −10 | −10 … −15 | −15 … −20 | < −20 |
| **SINR** (dB) | signal vs interference+noise — best throughput predictor | ≥ 20 | 13 … 20 | 0 … 13 | < 0 |
| **RSSI** (dBm) | total received power | ≥ −65 | −65 … −75 | −75 … −85 | < −85 |

Aiming workflow the MCP enables: run `signal-sample` while rotating/tilting the
antenna, watch **RSRP** climb and especially **SINR** improve, then `set-band`
to lock the band that gave the best stable SINR.

---

## 7. Typical assistant workflows

- **"Is my connection healthy?"** → `device-status` + `signal-status` +
  `failover-status`, summarised with quality ratings.
- **"Help me aim the antenna."** → `signal-sample` in a loop; report RSRP/SINR
  trend and when to stop.
- **"Make it faster/more stable."** → `band-status` → (optionally
  `scan-operators`) → `set-band` to the best band (with `confirm`).
- **"Hand the public IP to my UniFi."** → `connection-mode-status` →
  `set-connection-mode mode=passthrough mac=<unifi-wan-mac>` (with `confirm`).
- **"Don't blow my data cap."** → `data-usage` + `set-data-limit`.
- **"Recover automatically if it drops."** → `set-ping-reboot`.

---

## 8. Safety & confirmation model

Operations are classified as **safe** (read-only / inspection) or **disruptive**
(affect connectivity or device state). Disruptive operations —
`set-band`, `set-operator`, `scan-operators`, `set-connection-mode`, `set-wifi`,
`restore-state`, `reboot` — **require `confirm: true`**; without it the router
returns an actionable error explaining the impact and how to proceed. This
prevents an assistant from, say, rebooting the only uplink, dropping WiFi
clients, or overwriting live config mid-session.

`restore-state` is **dry-run-exempt**: it is `disruptive: true` but a
`dry_run: true` preview is allowed through the router gate without `confirm`
(via `mcp_core`'s `Operation.dryRunExempt`), so a plan can be previewed safely
while a real apply still requires `confirm: true`. The handler keeps its own
`confirm` check as defence-in-depth for direct (non-router) invocation.

Additional guards:

- **Single-flight** per device; mutating calls are serialised.
- **Read-back** after a mutation where practical (e.g. `set-band` re-reads
  `band-status`) so the result reflects the device's actual new state. The
  read-only verification ops ([§5.7](#57-verification--read-back-status)) give a
  focused confirmation: after `set-operator`/`set-band` check `modem-status` /
  `antenna-status`; after `set-connection-mode`/`reboot` check `uplink-status`.
- **Configuration backup & restore.** `save-state` is read-only on the device
  (it GETs each section via its `ConfigSection.endpoint`, strips any
  `{success, data}` envelope, and writes an encrypted local backup).
  `restore-state` rewrites live config and is **router-disruptive with a
  dry-run exemption**: `dry_run: true` previews the plan with no device write
  and needs no confirmation, while the real apply requires `confirm: true` and
  PUTs each stored payload back to its catalogue endpoint in a documented safe
  order (management-affecting `network`/`mobile`/`firewall` last, as they can
  drop the link mid-restore). An optional `--backup-root` confines both
  operations' paths to a directory. Backups **never store plaintext secrets**
  (see [§9](#9-security-considerations)). No factory reset / firmware flash is in
  scope — the reset before a restore is performed manually by the operator.
- **Read-only, bounded diagnostics.** `system-log` is non-disruptive and never
  mutates journal state. Its output is **batched/paginated** via the shared
  `mcp_core` pagination helpers (line clamp, per-message truncation, cursor
  paging) so a large log can't flood the assistant's context, and its `grep`
  filter is **injection-validated** by `mcp_core`'s `validateFilter` (rejecting
  command chaining, shell expansion and `..`). This mirrors the read-only
  command validator and output batching of the nix-infra-machine `journalctl`
  tool.


---

## 9. Security considerations

- **Credentials** come from env vars / a secret store, never logged, never echoed
  in tool output.
- **Least privilege:** use a dedicated RutOS user limited to the required API
  groups rather than `admin`.
- **TLS:** the router's certificate is self-signed; prefer **certificate
  pinning** over blanket `--insecure-tls`.
- **Network placement:** because management lives on the router's LAN IP in
  passthrough/bridge mode, restrict who/what can reach `https://<router>/api`
  (management VLAN / firewall rule on the UniFi side).
- **Backups at rest:** `save-state` writes human-readable YAML, but every
  sensitive leaf value is encrypted in place (AES-GCM-256 under a
  PBKDF2-HMAC-SHA256-derived key). The passphrase comes from `--backup-secret` /
  `TELTONIKA_BACKUP_SECRET` and is never written to disk; values already stored
  as one-way hashes are left as-is. If secrets are present but no passphrase is
  set, `save-state` refuses rather than writing plaintext. The manifest stores
  only a KDF salt and a verifier token (no key material), and decrypted secrets
  are never echoed in tool output.

---

## 10. Implementation roadmap

1. **Scaffold** *(done)* — workspace, package, single `teltonika` tool with the
   full operation enum + input schema.
2. **REST client** *(done)* — `lib/src/rutos/rest_client.dart`, built on the
   shared `mcp_core` package: login, bearer-token cache, single 401 re-auth,
   self-signed TLS, `/api/<version>` prefix, JSON helpers; unit-tested via an
   in-memory fake HTTP client and recorded fixtures.
3. **Verify endpoints** *(pending)* — confirm the **(verify)** paths/fields
   against the live TCR100 API for its firmware version; replace the
   representative `test/fixtures/` payloads with real captures.
4. **Signal group** *(done)* — `signal-status`, `signal-sample`, `serving-cell`.
5. **Mode + WiFi, band/operator, data/failover/reboot, device/diagnostics**
   *(done)* — each with the confirmation gate and read-back where practical.
6. **State backup & restore** *(done)* — `save-state` / `restore-state`:
   encrypted, human-readable multi-file YAML backups (per-field AES-GCM under a
   PBKDF2-derived key) and a verified, dry-run-able, confirm-gated restore.
7. **Docs & tests** *(done)* — unit, golden-regression and integration suites;
   design doc, READMEs and CHANGELOGs updated.

---

## 11. References

- Teltonika Networks Web API (developer portal) — https://developers.teltonika-networks.com/ and `/fundamentals`
- RutOS API overview — https://www.teltonika-networks.com/newsroom/rutos-api-the-key-to-remote-control-and-flexible-customization
- TCR100 (Teltonika Wiki) — https://wiki.teltonika-networks.com/view/TCR100
- Monitoring via JSON-RPC (RutOS) — https://wiki.teltonika-networks.com/view/Monitoring_via_JSON-RPC_windows_RutOS
- Mobile modes (NAT / Bridge / Passthrough) — https://community.teltonika.lt/t/differences-with-mobile-modes-nat-bridge-passthrough/1282
- IP Passthrough — https://www.teltonika-networks.com/newsroom/ip-passthrough-direct-connectivity-for-teltonika-devices
- Mobile Signal Strength Recommendations — https://wiki.teltonika-networks.com/view/Mobile_Signal_Strength_Recommendations

> *REST-only by design choice. The JSON-RPC/`ubus` interface (also available on
> RutOS) is intentionally out of scope here; it remains a fallback if a needed
> capability is missing from the REST API on this firmware.*
