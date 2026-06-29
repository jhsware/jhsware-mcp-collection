# netquality_mcp

MCP server that measures **internet connectivity quality and stability** from
the machine it runs on, against zero-setup public endpoints. It needs **no
configuration** to run.

It exposes a single `netquality` tool with two modes:

- **Spot check** — a quick, quality-rated QoS snapshot: latency, jitter, packet
  loss, DNS timing and optional down/up throughput. Good for validating a setup
  (e.g. after aiming an LTE antenna) or repeating an "is the line healthy now?"
  test.
- **Stability monitor** — a long-running background watch that takes light,
  periodic probes to catch frequent intermittent drops, then reports a final
  stable / marginal / unstable verdict.

See [docs/netquality-mcp-design.md](docs/netquality-mcp-design.md) for the full
operation catalogue, endpoint mapping, rating thresholds and the stability
session model.

## Operations

`latency`, `dns`, `download`, `upload`, `spot-check`, `stability-start`,
`stability-status`, `stability-stop`, `stability-list` — all on the single
`netquality` tool.

## Running

```bash
# from the repository root
dart run netquality_mcp
```

The server speaks the MCP stdio transport and is normally launched by its host
(Claude Code / Cowork). No configuration is required.

## Optional configuration

All optional; absent values fall back to public defaults. Provide via flags or
`NETQUALITY_*` environment variables.

| flag | env | description |
| --- | --- | --- |
| `--download-url` | `NETQUALITY_DOWNLOAD_URL` | throughput download endpoint |
| `--upload-url` | `NETQUALITY_UPLOAD_URL` | throughput upload endpoint |
| `--doh` (repeatable) | `NETQUALITY_DOH` | DoH JSON resolver URL(s) |
| `--latency-target` (repeatable) | `NETQUALITY_LATENCY_TARGETS` | `host:port` latency target(s) |
| `--dns-domain` (repeatable) | `NETQUALITY_DNS_DOMAINS` | domain(s) to resolve in DNS tests |
| `--insecure-tls` | `NETQUALITY_INSECURE_TLS` | accept self-signed TLS (self-hosted endpoints) |

> Behind a metered LTE uplink? Throughput probes move real megabytes; the
> stability monitor keeps `throughput` **off** by default and only runs light
> latency/DNS probes unless you opt in.

## Status

Scaffold — all nine operations are registered on the `netquality` tool as
not-yet-implemented placeholders; the zero-required config and the injectable
probe layer are in place. Spot and stability behaviour land in follow-up work.
