# Changelog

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
