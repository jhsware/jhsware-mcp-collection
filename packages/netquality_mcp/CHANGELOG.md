# Changelog

## 0.1.0

- Initial scaffold: the single `netquality` tool registered via `mcp_core`'s
  `OperationRouter` with all nine operations (`latency`, `dns`, `download`,
  `upload`, `spot-check`, `stability-start`, `stability-status`,
  `stability-stop`, `stability-list`) as not-yet-implemented placeholders.
- Zero-required `NetQualityConfig` (public defaults, optional flag/env
  overrides), the injectable probe abstractions (latency/throughput/DNS over an
  injected `http.Client` + `Clock`), the design doc, and the stdio entry point.
