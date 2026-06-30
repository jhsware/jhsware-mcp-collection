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
- **stats** — `summarize()` reduces a numeric series to a `Stats` value
  (count, min, max, avg, nearest-rank `p50`/`p95`, population stddev and
  consecutive-sample jitter); an empty series yields `Stats.empty()` instead of
  throwing.
- **Clock** — an injectable time source: wall-clock `now()` plus a monotonic
  `elapsed` for timing. `SystemClock` is the production implementation and the
  `measure()` helper times an async body, returning a `(value, elapsed)` record.
- **OperationRouter** — registers a single MCP tool whose `operation` enum
  dispatches to per-operation handlers, merges each operation's JSON-schema
  fragment into one input schema, and gates disruptive operations behind
  `confirm: true`.
- **ServerConfig** — parses host/username/password/insecure-tls/api-version and
  an optional backup secret (`--backup-secret` / `${PREFIX}_BACKUP_SECRET`) from
  CLI args with environment-variable fallbacks (configurable prefix); redacts
  secrets in `toString()`.
- **JsonHttpClient** — JSON GET/POST/PUT/DELETE with bearer-token injection, a
  single re-auth retry on 401, optional self-signed TLS, a request timeout and
  consistent error mapping.
- **TokenSession** — caches an auth token, refreshes it before expiry and on
  demand, de-duplicates concurrent authentications, and never logs secrets.
- **SecretCodec** — passphrase-based authenticated encryption (PBKDF2-HMAC-SHA256
  key derivation + AES-GCM-256) for individual secret values, emitting
  self-describing `ENC[v1:...]` tokens. Includes a salt generator, a known-marker
  `verifier()` for passphrase pre-checks, and a `sha256Hex` digest helper for
  per-file integrity checks. Salt/nonce sources are injectable for deterministic
  tests; key material is never logged or exposed.
- **YAML I/O** — `writeYaml` emits deterministic, canonical block-style YAML
  (sorted keys, conservative quoting), and `readYaml`/`yamlToPlain` parse it back
  into plain `Map`/`List`/scalar trees, for human-readable, round-trippable
  backups.
- **stdio bootstrap** — `runStdioServer` connects a server to a stdio transport.
- **logging** — a stderr logger with levels and a `redact` helper.

Test helpers (an in-memory fake HTTP client and a deterministic `FakeClock`)
live under `package:mcp_core/testing.dart`.

This package is workspace-internal (`publish_to: none`).
