# teltonika_mcp

An MCP server for managing and optimising a **Teltonika TCR100** LTE router
through the **RutOS REST API**.

> **Status: design + scaffold.** The `teltonika` tool and its full input schema
> are registered, but the operation handlers are not implemented yet — each
> returns a "not implemented" result. See
> [`docs/teltonika-mcp-design.md`](docs/teltonika-mcp-design.md) for the
> complete design, the REST endpoint mapping and the safety model.

## Target setup

The TCR100 is used as a **modem** connected to an external **LTE antenna**, in
**passthrough/bridge mode**, feeding a downstream **UniFi** router that handles
NAT/routing. WiFi on the TCR100 stays enabled — which is why the device is in
RutOS *passthrough* mode rather than full *bridge* mode (full bridge disables
the router's own services). The design document explains the distinction.

## Operations

A single `teltonika` tool dispatches on an `operation` enum:

- **Signal & antenna tuning** — `signal-status`, `signal-sample`, `serving-cell`
- **Band & operator control** — `band-status`, `set-band`, `scan-operators`, `set-operator`
- **Passthrough/bridge & WiFi** — `connection-mode-status`, `set-connection-mode`, `wifi-status`, `set-wifi`
- **Data, failover & recovery** — `data-usage`, `set-data-limit`, `failover-status`, `set-ping-reboot`, `reboot`
- **Device & diagnostics** — `device-status`, `firmware-status`, `ping`

Operations that disrupt the live connection (`set-band`, `set-operator`,
`scan-operators`, `set-connection-mode`, `reboot`) require `confirm: true`.

## Configuration

| Setting | CLI flag | Env var | Notes |
| --- | --- | --- | --- |
| Router host | `--host` | `TELTONIKA_HOST` | LAN-side management IP, reachable from the MCP host. |
| Username | `--username` | `TELTONIKA_USERNAME` | RutOS user (default `admin`). |
| Password | `--password` | `TELTONIKA_PASSWORD` | Prefer the env var or a secret store. |
| Allow self-signed TLS | `--insecure-tls` | `TELTONIKA_INSECURE_TLS` | The router presents a self-signed certificate. |

## Running

```bash
dart run teltonika_mcp --host 192.168.1.1 --username admin
```

See the [design document](docs/teltonika-mcp-design.md) for the full picture.
