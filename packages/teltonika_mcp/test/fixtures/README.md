# Test fixtures

These JSON payloads are **representative** samples shaped to exercise the model
parsers; they are **not** recordings from a live TCR100. Many RutOS endpoints and
field names are still marked **(verify)** in `docs/teltonika-mcp-design.md`.

During endpoint verification against the real device (roadmap step 3), replace
these with captured payloads for the installed firmware and tighten the model
field lists accordingly. Each fixture is the *inner* object a handler would pass
to a model after unwrapping the REST `{ success, data }` envelope.
