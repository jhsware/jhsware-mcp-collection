# Changelog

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
