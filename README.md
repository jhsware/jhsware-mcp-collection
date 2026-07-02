# mcp-collection

A collection of standalone [Model Context Protocol](https://modelcontextprotocol.io)
(MCP) servers, written in Dart and organised as a
[Dart workspace](https://dart.dev/tools/pub/workspaces).

Unlike the MCP servers that ship with `jhsware-code` (planner, filesystem, git,
fetch, …), the servers in this repository are **general-purpose home / network
infrastructure tools** and are intentionally decoupled from the agentic-coding
toolchain. Each server is a self-contained Dart package under `packages/` and
can be built and run on its own.

## Packages

| Package | Status | Description |
| --- | --- | --- |
| [`teltonika_mcp`](packages/teltonika_mcp) | Implemented | Manage and optimise a Teltonika **TCR100** LTE router (used as a modem with an external LTE antenna, in passthrough/bridge mode) via the RutOS REST API — 25 operations on a single tool, including encrypted `save-state` / `restore-state` config backup. |
| [`netquality_mcp`](packages/netquality_mcp) | Implemented | Measure internet connectivity **quality and stability** (latency, jitter, loss, DNS, throughput) against zero-setup public endpoints — a quick spot-check mode and a long-running stability monitor. |
| [`unifi_mcp`](packages/unifi_mcp) | Placeholder | Manage a UniFi network downstream of the TCR100 (future work). |

## Repository layout

```
mcp-collection/
├─ pubspec.yaml            # workspace root (lists members under `workspace:`)
├─ README.md               # this file
├─ CHANGELOG.md
└─ packages/
   ├─ mcp_core/            # shared building blocks
   ├─ teltonika_mcp/
   │  ├─ bin/              # stdio entry point
   │  ├─ lib/              # server + operations
   │  ├─ docs/             # design documents
   │  └─ pubspec.yaml
   ├─ netquality_mcp/      # connectivity quality / stability probes
   └─ unifi_mcp/
      └─ …                 # placeholder
```

## Requirements

- Dart SDK **>= 3.11.4** (the workspace resolves all member packages together).

## Getting started

```bash
# from the repository root
dart pub get          # resolves every workspace member at once
dart analyze          # static analysis across the workspace
dart test             # run unit tests
```

## Running a server

Each MCP server speaks the MCP stdio transport and is launched by its host
(Claude Code / Cowork, etc.) rather than run interactively. For local testing:

```bash
dart run teltonika_mcp --host 192.168.1.1 --username admin
# (credentials may also be supplied via environment variables — see the
#  package README and design document)

dart run netquality_mcp
# (no configuration required; optional --download-url/--doh/--latency-target/…)
```

## Design documents

- `teltonika_mcp`: [design](packages/teltonika_mcp/docs/teltonika-mcp-design.md) · [live-verification checklist](packages/teltonika_mcp/docs/live-verification-checklist.md)
- `netquality_mcp`: [packages/netquality_mcp/docs/netquality-mcp-design.md](packages/netquality_mcp/docs/netquality-mcp-design.md)

## License

Proprietary — © Sebastian / jhsware. All rights reserved (subject to change).
