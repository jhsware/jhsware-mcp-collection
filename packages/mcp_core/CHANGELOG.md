# Changelog

## 0.3.0

- Add `summarize()`/`Stats`: a reusable numeric-series summary (count, min,
  max, avg, nearest-rank `p50`/`p95`, population stddev and consecutive-sample
  jitter). An empty series yields `Stats.empty()` rather than throwing.
  Generalises the inlined `_stats` from `teltonika_mcp`'s `signal-sample`.
- Add an injectable `Clock` (wall-clock `now()` + monotonic `elapsed`),
  `SystemClock`, and a `measure()` timing helper. A deterministic `FakeClock`
  test double is exported from `package:mcp_core/testing.dart`.

## 0.2.0

- Add pagination/batching helpers (`clampLimit`, `truncateText`,
  `computeNextOffset`, `paginationMeta`, `paginatedJsonResult`) for
  context-safe, paginated high-volume reads.
- Add `validateFilter` (filter safety): quote-aware rejection of command
  chaining, shell expansion and path traversal in user-supplied filter/grep
  strings, before they reach an external command.

## 0.1.0

- Initial release: tool-result helpers, `OperationRouter` with confirm-gating,
  `ServerConfig` arg/env parsing, `JsonHttpClient`, `TokenSession`, stdio
  bootstrap, secret-safe logging, and a `fake_http` test helper.
