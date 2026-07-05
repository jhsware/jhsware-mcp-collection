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

> **Paths confirmed (2026-07) against the official TCR100 API reference
> (firmware 7.14.3 / API v1.6.3) at developers.teltonika-networks.com.** The
> remaining `(verify)` notes below are about response *field names/units*, not
> the endpoint paths.

|---|---|---|---|---|---|
| 1 | `signal-status`, `signal-sample`, `serving-cell` | `modems/status` | first modem object (tolerant `{data:[…]}` / keyed / bare) → `ModemStatus` (`rsrp`/`rsrq`/`sinr`/`rssi`/`band`/`cellid`/`conntype`/`operator`) | Call and confirm a modem object comes back with signal fields | Path: `firstModem`/getJson calls in `signal.dart`. Fields: candidate keys in `model/modem_status.dart` |
| 2 | `antenna-status` | `modems/status` | per-antenna RSRP fields → `AntennaStatus` (`rsrp0`/`rsrp1`, fallback whole-modem RSRP) | Confirm per-antenna keys exist | `model/antenna_status.dart` candidate keys |
| 3 | `modem-status` | `modems/status` | `ModemDetailStatus` (temperature, IMEI, IMSI, ICCID, uptime) | Confirm detail keys | `model/modem_detail_status.dart` |
| 4 | `band-status` | `sim_cards/config` (selection) + `modems/status` (active band) | `ModemConfig` + `ModemStatus` | **Path confirmed** (was `modems/config` → HTTP 501, does not exist). Confirm the band/operator field names within the SIM config | `model/modem_config.dart`; path in `band.dart` |
| 5 | `connection-mode-status`, `set-connection-mode` (read) | `interfaces/config` (mobile) | `InterfaceConfig` (mode + passthrough MAC) | **Path confirmed.** Confirm mode/mac fields | `model/interface_config.dart`; path in `connection.dart` |
| 6 | `wifi-status` | `wireless/status` (candidate `wireless/devices/status`) | `WirelessStatus` (radios, SSID, enabled) | Confirm status path + fields (TCR100 has no WiFi radio — may 404) | `model/wireless.dart`; path in `connection.dart` |
| 7 | `data-usage` | `data_usage/{interval}/status` | `DataUsage` (`tx`/`rx`/`period`, units bytes vs MB) | **Path confirmed.** Confirm units and the valid `interval` values (day/week/month) | `model/data_usage.dart`; path in `data.dart` |
| 8 | `failover-status` | `failover/status` | `FailoverStatus` (`status`/`uptime`/`interface`) | **Path confirmed** (was `internet/status`). Confirm state/uptime/route fields | `model/failover_status.dart`; path in `data.dart` |
| 9 | `uplink-status` | `interfaces/status` | `UplinkStatus` (2026-07 triage: the response lists ALL interfaces; a WAN-aware selector now picks the uplink — first-entry parsing had reported the `guest` bridge) | **Path confirmed.** Confirm the selector picks the mobile WAN and the field names | `selectUplinkInterface` in `status.dart`; `model/uplink_status.dart` |
| 10 | `device-status` | `system/device/status` (identity) + `system/device/usage/status` (memory/CPU/uptime) | `DeviceStatus` | **Paths confirmed** (usage is a SEPARATE endpoint — the cause of the null memory/CPU/uptime). Confirm memory/CPU units and field names | `flattenDeviceStatus` in `device.dart`; `model/device_status.dart` |
| 11 | `firmware-status` | `firmware/device/status` + `firmware/device/updates/status` | `FirmwareStatus` | **Paths confirmed** (was `system/fota/device/status`). Confirm field names | `model/firmware_status.dart`; path in `device.dart` |
| 12 | `system-log` | `events_log/config/system` | `LogPage`/`LogEntry` (severity/message/timestamp; PRI reduced mod 8) | **Path confirmed** (was `system/logs` → HTTP 403). Confirm entry shape (array vs newline string). Override without rebuild: `--log-path` / `TELTONIKA_LOG_PATH` | `RutosRestClient.defaultSystemLogPath`; `model/log_entry.dart` |
| 13 | `save-state` GETs (all sections) | `<section>/config` for each `ConfigSection.endpoint` (system, ntpclient, dhcp, dropbear, openvpn, ping_reboot, firewall, wireless, network, mobile, simcard) | raw UCI payload, envelope stripped by `unwrapConfigPayload` | For each section, GET and confirm a config payload returns (a 404 is tolerated and the section is skipped) | `backup/config_sections.dart` endpoints; unwrap in `rest_client.dart` |

Phase-1 note: `save-state` itself is read-only. Running `save-state` against the
live device is the fastest way to exercise every `<section>/config` GET at once
— sections that 404 appear in the result's `skipped_sections`.

---

## Phase 2 — low-risk mutations (reversible, do not drop the link)

| # | Operation | Path (PUT) | Request body | Verify safely | On mismatch |
|---|---|---|---|---|---|
| 14 | `set-data-limit` | `data_limit/config` | `{enabled, limit_mb, warning_percent}` | **Path confirmed** (was `mobile/data-limit`). Set a high limit, read it back via `data-usage`/config, then restore the prior value (or `limit_mb:0` to disable). Confirm body field names | Path/body in `data.dart` `_setDataLimit` |
| 15 | `set-ping-reboot` | `ping_reboot/config` | `{enabled, host?}` | Set a benign host (e.g. 8.8.8.8), read back, then `enabled:false` to disable | Path/body in `data.dart` `_setPingReboot` |

---

## Phase 3 — connection-affecting mutations (⚠ can drop management access)

Every operation here is router-gated on `confirm: true`. Before running any of
them: take a `save-state` backup, note the current value, and keep an
out-of-band path to the router.

| # | Operation | Path | Request body | Risk & verify | On mismatch |
|---|---|---|---|---|---|
| 16 | `set-band` | PUT `sim_cards/config` | band selection | **Path confirmed** (was `modems/config`, which does not exist → HTTP 501). Re-selecting bands can drop the LTE link. Verify by reading `band-status` back; confirm the per-SIM band field names | `band.dart` `_setBand` |
| 17 | `set-operator` | PUT `sim_cards/config` | operator selection | **Path confirmed** (was `modems/config`). **Drops the connection** while re-registering. Confirm the per-SIM operator field names; roll back to automatic | `band.dart` |
| 18 | `scan-operators` | GET `modems/scan/status` (results); trigger via POST `modems/{id}/actions/scan_network` | (scan) | **Read path confirmed** (was `modems/network/operators`). A fresh scan **suspends data** and needs a modem id | `band.dart` `_scanOperators` |
| 19 | `set-connection-mode` | PUT `interfaces/config/mobile` | `{mode, mac?}` | Switching passthrough/bridge/NAT reshapes the LAN; downstream clients may lose their lease | `connection.dart` `_setConnectionMode` |
| 20 | `set-wifi` | PUT `wireless/config` | radio/enabled/ssid/password | Disabling a radio or changing SSID/password **disconnects WiFi clients** (including, possibly, your own session) | `connection.dart` `_setWifi` |
| 21 | `restore-state` | PUT `<section>/config` per section, in `restoreRank` order | decrypted section payloads | Applies whole-config sections in a safe order (system→…→mobile/simcard last); a bad payload can lock you out. Verify first with `dry_run:true`, then apply a single low-rank section (e.g. `sections: system`) before a full restore | `state.dart` `_restoreState`; endpoints in `config_sections.dart` |
| 22 | `reboot` | POST `system/actions/reboot` | (none) | **Drops all connectivity** for a minute or two. Only confirm the endpoint responds and the device returns | `data.dart` `_reboot` |

---

When a row is confirmed, remove the matching `TODO(verify)` / `(verify)` comment
in the referenced file and, if a path or field differed, update the constant or
the model's candidate-key list in the same change. Keep the design doc §3
endpoint table in sync.
