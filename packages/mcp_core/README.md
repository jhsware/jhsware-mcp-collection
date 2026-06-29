# mcp_core

Reusable building blocks for the MCP servers in this workspace.

Provides:

- **tool results** — `actionableError`, `textResult`, `jsonResult` helpers that
  return `CallToolResult`s with a consistent shape.
- **pagination** — `clampLimit`, `truncateText`, `computeNextOffset`,
  `paginationMeta` and `paginatedJsonResult` for batching/paginating
  high-volume reads (lines clamp, truncation marker, a flat JSON envelope with
  `returned`/`truncated`/`next_cursor`/`next_offset` and an echoed query) so a
  tool never floods an LLM's context.
- **filter safety** — `validateFilter` rejects command chaining (`;`, `|`,
  `&&`, `||`), shell expansion (`$`, backtick, `$(`, `((`) and path traversal
  (`..`) in user-supplied filter/grep strings, quote-aware, before they reach
  an external command.
- **OperationRouter** — registers a single MCP tool whose `operation` enum
  dispatches to per-operation handlers, merges each operation's JSON-schema
  fragment into one input schema, and gates disruptive operations behind
  `confirm: true`.
- **ServerConfig** — parses host/username/password/insecure-tls/api-version from
  CLI args with environment-variable fallbacks (configurable prefix); redacts
  secrets in `toString()`.
- **JsonHttpClient** — JSON GET/POST/PUT/DELETE with bearer-token injection, a
  single re-auth retry on 401, optional self-signed TLS, a request timeout and
  consistent error mapping.
- **TokenSession** — caches an auth token, refreshes it before expiry and on
  demand, de-duplicates concurrent authentications, and never logs secrets.
- **stdio bootstrap** — `runStdioServer` connects a server to a stdio transport.
- **logging** — a stderr logger with levels and a `redact` helper.

Test helpers (an in-memory fake HTTP client) live under
`package:mcp_core/testing.dart`.

This package is workspace-internal (`publish_to: none`).
