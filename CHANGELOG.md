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
- `teltonika_mcp` package: full implementation of all 23 operations for the
  Teltonika TCR100 (RutOS REST API) on top of `mcp_core`, with unit, golden
  regression and integration tests — including read-only `system-log`
  (batched/paginated) and `modem-status` / `antenna-status` / `uplink-status`
  read-backs, all on the single `teltonika` tool.
- `unifi_mcp` package: placeholder scaffold so the workspace resolves.
