# Changelog

## 0.2.0

- Stability-monitor lifecycle & robustness hardening (2026-07 review):
  - `stability-stop` now returns promptly: the inter-tick sleep is raced against
    a stop signal, so stopping mid-interval no longer blocks up to the interval.
  - A finished session freezes its `elapsed`/`ticks` at finish instead of
    reporting an ever-growing elapsed in `stability-status`/`-list`/report.
  - The probe loop is fully guarded: a probe that throws is recorded as a
    `probe-error` incident and counted in a new `tick_errors` field, and any
    residual error still finishes the session cleanly rather than surfacing as an
    unhandled async error.
  - `MonitorRegistry` retains at most `maxFinished` (default 20) finished
    sessions, evicting the oldest first; running sessions are never evicted.
- Probe fixes:
  - Throughput `download` applies its deadline to the whole transfer (a stalled
    body stream now times out instead of hanging); `download` and `upload` both
    treat any 2xx as success.
  - The DoH probe tries every configured resolver in order when no explicit
    resolver is given (first success wins, last failure returned), and preserves
    query parameters already present in a resolver URL.
  - `parseTarget` supports bracketed (`[::1]:443`) and bare (`2606:4700::1111`)
    IPv6 latency targets.
- Removed an import-time `http.Client` leak: the operation-name lists are now
  derived from a single throwaway router whose client is closed immediately.
- `NetQualityConfig.parse` uses `mcp_core`'s shared `parseFlagArgs`, fixing the
  `--flag --flag` value-consumption bug (`--doh --download-url x` no longer
  records `--download-url` as a DoH resolver).
## 0.1.0

- Single `netquality` tool (via `mcp_core`'s `OperationRouter`) with nine
  operations and zero required configuration.
- **Spot mode** — `latency` (TCP-connect RTT, jitter, loss), `dns` (DoH JSON
  resolution timing/success), `download`/`upload` (Cloudflare throughput), and a
  composite `spot-check`; all quality-rated.
- **Stability mode** — `stability-start/status/stop/list`: a bounded background
  monitor (light latency/DNS by default, opt-in throughput) that detects
  intermittent loss/latency/DNS/throughput incidents, offers cursor-based
  incremental feedback, and ends with a stable/marginal/unstable verdict.
- Zero-required `NetQualityConfig` (public defaults + optional flag/env
  overrides) and an injectable probe layer (`http.Client` + `Clock`) for fully
  offline unit, golden-regression and integration tests; plus the design doc.
