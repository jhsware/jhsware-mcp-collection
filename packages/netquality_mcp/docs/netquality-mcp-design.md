# netquality_mcp — design

MCP server that measures **internet connectivity quality and stability** from
the machine it runs on, against zero-setup public endpoints. It has no device to
log into and **requires no configuration**; every endpoint has a documented
public default and an optional override for self-hosted equivalents.

> Status markers: entries marked `(verify)` describe an endpoint request/response
> shape that has not yet been confirmed against a live run and must be validated
> (and the goldens/fixtures refreshed) during endpoint verification.
## Implementation status

Both modes are **implemented** on top of `mcp_core` and covered by offline unit,
golden-regression and integration tests (fake `http.Client` + `FakeClock`); see
the package README for how to run them. The endpoint request/response shapes
marked `(verify)` below are exercised against their assumed shapes in tests and
still need confirmation against a live run (refresh the goldens/fixtures once
confirmed) — they are the only outstanding items.


## 1. Purpose

Two complementary jobs, exposed by one tool:

1. **Spot check** — a short QoS snapshot (latency, jitter, packet loss, DNS
   timing, and optional down/up throughput), quality-rated. Use it to validate a
   new setup (e.g. after aiming an LTE antenna) or to repeat a quick "is the line
   healthy right now?" test.
2. **Stability monitor** — a long-running background watch that takes light,
   periodic probes to catch **frequent intermittent drops** that a single spot
   check would miss, and reports a final stable / marginal / unstable verdict.

The companion server `teltonika_mcp` explains *why the radio link* looks the way
it does (RSRP/RSRQ/SINR, band, operator); `netquality_mcp` measures *what the
resulting internet experience* actually is. They are independent.

## 2. Tool surface

A single MCP tool, **`netquality`**, built on `mcp_core`'s `OperationRouter`
(same single-tool/many-operations pattern as `teltonika`). The `operation`
argument selects one of nine operations; per-operation parameters are merged into
one input schema. None of the operations disrupt the live system, so none are
`confirm`-gated.

| # | operation | mode | summary |
| - | --- | --- | --- |
| 1 | `latency` | spot | RTT + jitter + loss to the latency targets |
| 2 | `dns` | spot | resolution time + success across resolvers/domains |
| 3 | `download` | spot | downlink throughput (Cloudflare `__down`) |
| 4 | `upload` | spot | uplink throughput (Cloudflare `__up`) |
| 5 | `spot-check` | spot | composite of 1–4, single quality-rated snapshot |
| 6 | `stability-start` | stability | start a background monitor → `session_id` |
| 7 | `stability-status` | stability | rolling aggregates + new incidents since a cursor |
| 8 | `stability-stop` | stability | stop a session and return the final verdict |
| 9 | `stability-list` | stability | list known sessions and their state |

## 3. Operation catalogue

### 3.1 `latency`

- **Parameters:** `samples` (int, default 10), `interval_ms` (int, default 200),
  `target` (string, optional — overrides the configured latency targets for this
  call).
- **Method:** for each sample, open a TCP connection to a target `host:port` and
  record the connect time as RTT; a failed/timed-out connect counts as a lost
  sample. Default targets `1.1.1.1:443` and `8.8.8.8:443` (TCP connect needs no
  TLS handshake and no payload, so it is cheap and metering-friendly). An HTTPS
  TTFB probe to `speed.cloudflare.com` is an alternative target shape `(verify)`.
- **Output:** per-target `summarize()` of RTT (min/avg/p50/p95/max, **jitter**),
  sample count, **loss %**, and a quality rating.

### 3.2 `dns`

- **Parameters:** `domain` (string, optional — defaults to iterating the
  configured DNS test domains), `resolver` (string, optional — a DoH URL;
  defaults to iterating the configured resolvers).
- **Method:** issue a DoH JSON query and time it. Cloudflare
  `https://cloudflare-dns.com/dns-query?name=<d>&type=A` and Google
  `https://dns.google/resolve?name=<d>&type=A`, both with header
  `accept: application/dns-json`. The JSON exposes a `Status` field (0 = NOERROR)
  and an `Answer` array; success = `Status == 0` and ≥1 answer `(verify)`.
- **Output:** per (resolver, domain) success flag, resolution time (ms), answer
  count; aggregate timing via `summarize()` and a rating.

### 3.3 `download`

- **Parameters:** `bytes` (int, default 10_000_000 = 10 MB, clamped to a safe
  range).
- **Method:** GET `https://speed.cloudflare.com/__down?bytes=N`, stream and count
  the body, time it with the injected `Clock`'s monotonic source. Throughput
  `mbps = bytes * 8 / elapsedSeconds / 1e6`. `(verify)` exact query parameter
  name (`bytes`) and any size cap.
- **Output:** bytes transferred, elapsed ms, Mbps, rating.

### 3.4 `upload`

- **Parameters:** `bytes` (int, default 5_000_000 = 5 MB, clamped).
- **Method:** POST a generated body of N bytes to
  `https://speed.cloudflare.com/__up`, time it. Mbps as above. `(verify)` that
  `__up` accepts an arbitrary body and discards it.
- **Output:** bytes sent, elapsed ms, Mbps, rating. **Consumes uplink data** —
  see §5.

### 3.5 `spot-check`

- **Parameters:** `throughput` (bool, default `true`) — when `false`, runs only
  latency + DNS (no metered transfer); `download_bytes` / `upload_bytes`
  overrides; otherwise the union of the sub-operation parameters.
- **Method:** runs `latency`, `dns`, and (if `throughput`) `download` + `upload`,
  then folds the per-section ratings into one overall rating.
- **Output:** a single normalized snapshot `{latency, dns, download, upload,
  overall}` with each section quality-rated.

### 3.6 Stability operations

See §6 for the session model. Summary of parameters:

- `stability-start`: `duration_minutes` (int, default 60, 0 = until stopped),
  `interval_seconds` (int, default 30), `throughput` (bool, default **false** —
  light by default; see §5), `targets`/`domains` overrides. Returns a
  `session_id`.
- `stability-status`: `session_id` (string, required), `cursor` (int, optional) —
  returns rolling aggregates plus incidents recorded **after** `cursor`, and a
  `next_cursor` for the following poll.
- `stability-stop`: `session_id` (string, required) — stops the monitor and
  returns the final verdict.
- `stability-list`: no parameters — lists sessions with state and started/updated
  times.

## 4. Public endpoints

| Purpose | Endpoint | Notes |
| --- | --- | --- |
| Download | `https://speed.cloudflare.com/__down?bytes=N` | no auth; size via query `(verify)` |
| Upload | `https://speed.cloudflare.com/__up` | POST body of N bytes `(verify)` |
| DNS (Cloudflare) | `https://cloudflare-dns.com/dns-query` | DoH JSON, `accept: application/dns-json` |
| DNS (Google) | `https://dns.google/resolve` | DoH JSON |
| Latency | TCP connect to `1.1.1.1:443`, `8.8.8.8:443` | no payload; HTTPS TTFB to `speed.cloudflare.com` alt `(verify)` |

All are overridable (see §7) for self-hosted endpoints (e.g. a private LibreSpeed
or a corporate DoH resolver). `--insecure-tls` allows self-signed endpoints.

## 5. Quality ratings

Ratings are `excellent` / `good` / `fair` / `poor`, applied per metric and then
reduced to an overall rating (the worst section dominates). Default thresholds
(tunable in code; `(verify)` against real-world LTE baselines):

| metric | excellent | good | fair | poor |
| --- | --- | --- | --- | --- |
| latency avg (ms) | ≤ 30 | ≤ 60 | ≤ 120 | > 120 |
| jitter (ms) | ≤ 5 | ≤ 15 | ≤ 30 | > 30 |
| packet loss (%) | 0 | ≤ 1 | ≤ 3 | > 3 |
| DNS resolve (ms) | ≤ 30 | ≤ 70 | ≤ 150 | > 150 |
| download (Mbps) | ≥ 100 | ≥ 25 | ≥ 5 | < 5 |
| upload (Mbps) | ≥ 20 | ≥ 5 | ≥ 1 | < 1 |

## 6. Data usage & metering (LTE-friendly defaults)

This server is expected to run behind a **metered LTE uplink**, so it must not
silently burn the data plan:

- **Latency and DNS probes are tiny** (a TCP handshake; a sub-kilobyte DoH JSON)
  and are always safe to repeat.
- **Throughput probes move real megabytes.** `download`/`upload` are explicit
  user actions, and the **stability monitor defaults `throughput` to `false`** —
  it watches with light latency/DNS probes only, unless the caller opts in.
- Default sizes (10 MB down / 5 MB up) and the stability interval (30 s) are
  chosen to be informative without being wasteful, and are all overridable.

## 7. Stability session model

A session is an in-process, bounded background loop driven by the injected
`Clock`, so it is fully deterministic under test (a `FakeClock` advances time;
no real waiting).

Lifecycle:

1. **start** — allocate a `session_id`, capture config (interval, duration,
   throughput opt-in, targets/domains), and begin the loop. Each tick runs the
   light probes, appends a sample to rolling aggregates, and — when a tick
   crosses a drop threshold (e.g. a failed latency/DNS round, or loss/latency
   over a limit) — records an **incident** with a timestamp and monotonic index.
   The loop is fully guarded: a probe that throws unexpectedly is recorded as a
   `probe-error` incident (and counted in `tick_errors`) and the loop continues;
   no probe failure can crash the server with an unhandled async error.
2. **status** — return rolling aggregates (uptime %, latency/jitter/loss
   `summarize()`, sample count, elapsed, `tick_errors`) and **incidents after
   `cursor`**, plus `next_cursor`. This cursor-based feedback lets a caller poll
   periodically and only see what is new (reusing the `mcp_core` pagination/cursor
   convention). Once a session finishes, its `elapsed`/`ticks` are **frozen** at
   the finish point, so a finished session never reports an ever-growing elapsed.
3. **stop** — end the loop **promptly** (the inter-tick sleep is raced against a
   stop signal, so a stop mid-interval does not wait out the remaining interval)
   and return the final **verdict**:
   - `stable` — no/again-negligible incidents, metrics within `good`+.
   - `marginal` — occasional incidents or `fair` metrics.
   - `unstable` — frequent incidents / sustained `poor` metrics (the
     intermittent-drop case this mode exists to catch).
4. **list** — enumerate sessions with state (`running`/`stopped`), start/last-tick
   times and a one-line summary.

Sessions live in an in-memory registry. Bounding by `duration_minutes` ensures a
monitor started and forgotten eventually stops on its own, and the registry
retains at most `maxFinished` (default 20) finished sessions — evicting the
oldest first, never a running one — so memory stays bounded on a long-lived
server. Latency targets accept IPv4/hostnames as well as IPv6 (`[::1]:443` or a
bare `2606:4700::1111`).

## 8. Testing approach

Every probe takes an injected `http.Client` (use `mcp_core`'s `FakeHttpClient`)
and a `Clock` (use `FakeClock`), so:

- **unit tests** drive each probe with scripted fake responses and assert the
  parsed metrics/ratings,
- **regression/golden tests** drive the whole tool end-to-end against fake HTTP
  and assert `test/golden/*.json`,
- **integration tests** exercise all nine operations over a fake client,
- **stability tests** advance a `FakeClock` to run many ticks instantly and
  assert incident detection and the final verdict.

No test makes a live network call. Tags (`regression`, `integration`) mirror
`teltonika_mcp`'s `dart_test.yaml`.

## 9. Configuration

`NetQualityConfig.parse(args, env, envPrefix: 'NETQUALITY')` — **never throws**;
absent values fall back to the documented defaults.

| flag | env | type | default |
| --- | --- | --- | --- |
| `--download-url` | `NETQUALITY_DOWNLOAD_URL` | string | `https://speed.cloudflare.com/__down` |
| `--upload-url` | `NETQUALITY_UPLOAD_URL` | string | `https://speed.cloudflare.com/__up` |
| `--doh` (repeatable) | `NETQUALITY_DOH` (comma-sep) | list | Cloudflare + Google DoH JSON |
| `--latency-target` (repeatable) | `NETQUALITY_LATENCY_TARGETS` (comma-sep) | list | `1.1.1.1:443`, `8.8.8.8:443` |
| `--dns-domain` (repeatable) | `NETQUALITY_DNS_DOMAINS` (comma-sep) | list | `example.com`, `cloudflare.com`, `google.com` |
| `--insecure-tls` | `NETQUALITY_INSECURE_TLS` | bool | `false` |
