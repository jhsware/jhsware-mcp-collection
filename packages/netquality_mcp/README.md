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

## Usage

A spot check (latency + DNS + throughput, quality-rated):

```json
{ "operation": "spot-check" }
```

Latency + DNS only (no metered data transfer):

```json
{ "operation": "spot-check", "skip_speed": true }
```

A long-term stability watch — start, poll for incremental feedback, then stop
for the verdict:

```json
{ "operation": "stability-start", "duration": "2h", "interval": "30s" }
// -> { "session_id": "sess-1", "poll_after_seconds": 30, ... }

{ "operation": "stability-status", "session_id": "sess-1", "cursor": 0 }
// -> rolling aggregates + incidents newer than the cursor (+ next_cursor)

{ "operation": "stability-stop", "session_id": "sess-1" }
// -> final report: aggregates, incidents, and a stable/marginal/unstable verdict
```

By default the monitor runs only light latency/DNS probes; pass
`"include_throughput": true` to also sample throughput periodically.

## Optional configuration

All optional; absent values fall back to public defaults. Provide via flags or
`NETQUALITY_*` environment variables.

| flag | env | description |
| --- | --- | --- |
| `--download-url` | `NETQUALITY_DOWNLOAD_URL` | throughput download endpoint |
| `--upload-url` | `NETQUALITY_UPLOAD_URL` | throughput upload endpoint |
| `--doh` (repeatable) | `NETQUALITY_DOH` | DoH JSON resolver URL(s) |
| `--latency-target` (repeatable) | `NETQUALITY_LATENCY_TARGETS` | `host:port` latency target(s); IPv6 as `[::1]:443` or bare `2606:4700::1111` |
| `--dns-domain` (repeatable) | `NETQUALITY_DNS_DOMAINS` | domain(s) to resolve in DNS tests |
| `--insecure-tls` | `NETQUALITY_INSECURE_TLS` | accept self-signed TLS (self-hosted endpoints) |

> Behind a metered LTE uplink? Only the `download`/`upload` operations and the
> opt-in `include_throughput` monitoring move real megabytes. The stability
> monitor keeps throughput **off** by default and runs only light latency/DNS
> probes.

## Testing

Every probe runs behind an injected `http.Client` + `Clock`, so the suite is
fully offline and deterministic:

```bash
dart test                 # everything (unit + regression + integration)
dart test -t regression   # only golden-regression tests
dart test -t integration  # only the full-surface integration test
dart test -x integration  # exclude the integration test
```

Golden JSON lives in `test/golden/`. After an intentional change to an
operation's output, run the relevant `*_regression_test.dart`, review the diff,
then update the matching `test/golden/*.json`.
