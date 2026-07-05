# TCR100 live-verification checklist

Every RutOS REST path this server uses is currently a best-guess marked
`(verify)` / `TODO(verify)` in the source. This checklist enumerates each one so
a **supervised** session against a real Teltonika TCR100 can confirm the path,
request shape and response fields, then remove the corresponding `TODO(verify)`
comment and correct the constant/model where they differ.

Writing this checklist is the deliverable; performing the verification is a
separate, user-run session (it touches a live device).

## How to run against the device

```bash
dart run teltonika_mcp \
  --host <router-ip> --username <user> --password <pass> \
  --insecure-tls            # RutOS ships a self-signed certificate
# or via env: TELTONIKA_HOST / TELTONIKA_USERNAME / TELTONIKA_PASSWORD
```

Functional endpoints resolve to `/api/<version>/<path>` (default version `v1`,
override with `--api-version`); `login`/`logout` live directly under `/api`.
Every path below is written **relative to `/api/<version>`**.

Two paths flagged by the 2026-07 live triage (both returned HTTP 403) can be
overridden per device without a rebuild: `--log-path` / `TELTONIKA_LOG_PATH`
(system-log; default `events_log/config/system`) and `--ping-path` /
`TELTONIKA_PING_PATH` (ping; default `diagnostics/ping`).

## Safety principles

- Work strictly top-down: **Phase 1 (read-only) first**, then Phase 2, then
  Phase 3. Do not touch a mutation phase until the reads it depends on are
  confirmed.
- Before any Phase 3 mutation: have **out-of-band access** to the router (serial
  console or a second link) and a **rollback plan** (a fresh `save-state`
  backup, and the previous value noted). Several Phase 3 operations can drop the
  management connection.
- On mismatch, fix the smallest thing: a wrong path is a constant in
  `rest_client.dart` / `backup/config_sections.dart` / the operation file; a
  wrong field name is a candidate-key list in the corresponding `model/*.dart`
  (parsing is tolerant — it already tries several candidate keys, so usually you
  just add the real key).
- When an endpoint is confirmed, delete its `TODO(verify)` / `(verify)` comment
  so the remaining markers always reflect what is still unverified.

---

## Phase 1 — read-only endpoints (safe to call freely)

| # | Operation(s) | Path (GET) | Response → parsed by | Verify | On mismatch |
|---|---|---|---|---|---|
| 1 | `signal-status`, `signal-sample`, `serving-cell` | `modems/status` | first modem object (tolerant `{data:[…]}` / keyed / bare) → `ModemStatus` (`rsrp`/`rsrq`/`sinr`/`rssi`/`band`/`cellid`/`conntype`/`operator`) | Call and confirm a modem object comes back with signal fields | Path: `firstModem`/getJson calls in `signal.dart`. Fields: candidate keys in `model/modem_status.dart` |
| 2 | `antenna-status` | `modems/status` | per-antenna RSRP fields → `AntennaStatus` (`rsrp0`/`rsrp1`, fallback whole-modem RSRP) | Confirm per-antenna keys exist | `model/antenna_status.dart` candidate keys |
| 3 | `modem-status` | `modems/status` | `ModemDetailStatus` (temperature, IMEI, IMSI, ICCID, uptime) | Confirm detail keys | `model/modem_detail_status.dart` |
| 4 | `band-status`, band/operator reads | `modems/config` | `ModemConfig` (allowed/selected bands, operator selection) | Confirm band/operator field names | `model/modem_config.dart`; path in `band.dart` |
| 5 | `connection-mode-status`, `set-connection-mode` (read) | `interfaces/config` (mobile) | `InterfaceConfig` (mode + passthrough MAC) | Confirm mode/mac fields | `model/interface_config.dart`; path in `connection.dart` |
| 6 | `wifi-status` | `wireless/status` (candidate `wireless/devices/status`) | `WirelessStatus` (radios, SSID, enabled) | Confirm status path + fields | `model/wireless.dart`; path in `connection.dart` |
| 7 | `data-usage` | `mobile/usage` | `DataUsage` (`tx`/`rx`/`period`, units bytes vs MB) | Confirm endpoint **and units** | `model/data_usage.dart` |
| 8 | `failover-status` | `internet/status` (candidate mwan status) | `FailoverStatus` (`status`/`uptime`/`interface`) | Confirm state/uptime/route fields | `model/failover_status.dart`; path in `data.dart` |
| 9 | `uplink-status` | `interfaces/status` (candidate `internet/status`) | `UplinkStatus` (2026-07 triage: the response lists ALL interfaces; a WAN-aware selector now picks the uplink — first-entry parsing had reported the `guest` bridge) | Confirm path + fields, and that the selector picks the mobile WAN | `selectUplinkInterface` in `status.dart`; `model/uplink_status.dart` |
| 10 | `device-status` | `system/device/status` | `DeviceStatus` (memory/CPU — **units** TODO; 2026-07 triage: grouped sub-objects are merged flat via `flattenDeviceStatus`, memory derived from `{total, free}`, CPU from a loadavg list) | Confirm memory/CPU units (percent vs fraction vs bytes) and the real field names | `flattenDeviceStatus` in `device.dart`; `model/device_status.dart` |
| 11 | `firmware-status` | `system/fota/device/status` | `FirmwareStatus` | Confirm FOTA fields | `model/firmware_status.dart` |
| 12 | `system-log` | `events_log/config/system` (default per Web API fundamentals; 2026-07 triage: the earlier guess `system/logs` → HTTP 403. Override without rebuild: `--log-path` / `TELTONIKA_LOG_PATH`) | `LogPage`/`LogEntry` (severity/message/timestamp; PRI reduced mod 8) | Confirm the real log path + entry shape (array vs newline string) | `RutosRestClient.defaultSystemLogPath`; `model/log_entry.dart` |
| 13 | `save-state` GETs (all sections) | `<section>/config` for each `ConfigSection.endpoint` (system, ntpclient, dhcp, dropbear, openvpn, ping_reboot, firewall, wireless, network, mobile, simcard) | raw UCI payload, envelope stripped by `unwrapConfigPayload` | For each section, GET and confirm a config payload returns (a 404 is tolerated and the section is skipped) | `backup/config_sections.dart` endpoints; unwrap in `rest_client.dart` |

Phase-1 note: `save-state` itself is read-only. Running `save-state` against the
live device is the fastest way to exercise every `<section>/config` GET at once
— sections that 404 appear in the result's `skipped_sections`.

---

## Phase 2 — low-risk mutations (reversible, do not drop the link)

| # | Operation | Path (PUT) | Request body | Verify safely | On mismatch |
|---|---|---|---|---|---|
| 14 | `set-data-limit` | `mobile/data-limit` | `{enabled, limit_mb, warning_percent}` | Set a high limit, read it back via `data-usage`/config, then restore the prior value (or `limit_mb:0` to disable) | Path/body in `data.dart` `_setDataLimit` |
| 15 | `set-ping-reboot` | `ping_reboot/config` | `{enabled, host?}` | Set a benign host (e.g. 8.8.8.8), read back, then `enabled:false` to disable | Path/body in `data.dart` `_setPingReboot` |

---

## Phase 3 — connection-affecting mutations (⚠ can drop management access)

Every operation here is router-gated on `confirm: true`. Before running any of
them: take a `save-state` backup, note the current value, and keep an
out-of-band path to the router.

| # | Operation | Path | Request body | Risk & verify | On mismatch |
|---|---|---|---|---|---|
| 16 | `set-band` | PUT `modems/config` | band selection | Re-selecting bands can drop the LTE link. Verify by reading `band-status` back; keep the modem's default bands to roll back | `band.dart` `_setBand` |
| 17 | `set-operator` | PUT `modems/config` | operator selection | **Drops the connection** while re-registering. Roll back to automatic operator selection | `band.dart` |
| 18 | `scan-operators` | `modems/network/operators` | (scan) | A network scan **suspends data** for its duration | `band.dart` `_scanOperators` |
| 19 | `set-connection-mode` | PUT `interfaces/config/mobile` | `{mode, mac?}` | Switching passthrough/bridge/NAT reshapes the LAN; downstream clients may lose their lease | `connection.dart` `_setConnectionMode` |
| 20 | `set-wifi` | PUT `wireless/config` | radio/enabled/ssid/password | Disabling a radio or changing SSID/password **disconnects WiFi clients** (including, possibly, your own session) | `connection.dart` `_setWifi` |
| 21 | `restore-state` | PUT `<section>/config` per section, in `restoreRank` order | decrypted section payloads | Applies whole-config sections in a safe order (system→…→mobile/simcard last); a bad payload can lock you out. Verify first with `dry_run:true`, then apply a single low-rank section (e.g. `sections: system`) before a full restore | `state.dart` `_restoreState`; endpoints in `config_sections.dart` |
| 22 | `reboot` | POST `system/actions/reboot` | (none) | **Drops all connectivity** for a minute or two. Only confirm the endpoint responds and the device returns | `data.dart` `_reboot` |

---

When a row is confirmed, remove the matching `TODO(verify)` / `(verify)` comment
in the referenced file and, if a path or field differed, update the constant or
the model's candidate-key list in the same change. Keep the design doc §3
endpoint table in sync.
