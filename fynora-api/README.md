# fynora-api

Rust HTTP API built on axum and tokio. Compiles to one static binary and runs on the OCI `VM.Standard.E2.1.Micro` instance (1 OCPU, 952 MB RAM, Ubuntu 20.04 x86_64). It stores generated content locally and calls OpenAI for text and image generation.

## Routes

All routes are mounted under `/fynora-api` and require an API key (see [Authentication](#authentication)).

| Method | Path | Response |
| --- | --- | --- |
| GET | `/fynora-api/health` | `{"status":"ok","service":"fynora-api","version":"0.1.0"}` |
| GET | `/fynora-api/v1/ping` | `{"message":"pong"}` |
| GET | `/fynora-api/v1/info` | service name, crate version, API version |
| GET | `/fynora-api/v1/content?type=text\|image` | generated items, newest first; `type` filter is optional |
| GET | `/fynora-api/v1/content/{id}` | one content item |
| DELETE | `/fynora-api/v1/content/{id}` | `204`, removes the item and its image file |
| POST | `/fynora-api/v1/content/generate` | `201`, creates text or image content via OpenAI |
| GET | `/fynora-api/v1/content/{id}/image` | `image/png` bytes for an image item |
| any | unknown path | `404` with `{"error":"not_found"}` |

## Authentication

Requests need a key in one of these places:

- query string: `?key=fynora0011`
- header: `x-api-key: fynora0011` (or `key: fynora0011`)
- bearer header: `Authorization: Bearer fynora0011`

By default the accepted keys come from `api_keys.json`, compiled into the binary with `include_str!`. The file currently contains `fynora0011`, `fynora0022`, and `fynora0033`. If `API_TOKEN` is set in the environment, only that token is accepted and the file keys stop working.

These shared keys ship inside the API binary and the Android app, so they only gate casual access. Use `API_TOKEN` and rebuild the app with a matching `API_KEY` for a private deployment.

## Content API

### Generate

`POST /fynora-api/v1/content/generate` accepts JSON up to 64 KB:

| Field | Type | Notes |
| --- | --- | --- |
| `type` | string | `text` or `image` (required) |
| `topic` | string | up to 300 characters |
| `tone` | string | up to 100 characters |
| `prompt` | string | up to 2000 characters; replaces `topic` and `tone` when set |

`topic` or `prompt` is required. When only `topic` is given, the server builds the prompt from `topic` and optional `tone`.

Text items look like:

```json
{
  "id": "6f2c7d7e-3c1d-4d0a-9f7a-0f4e2a9d8c11",
  "type": "text",
  "text": "Slow mornings start with one good cup...",
  "prompt": "Write a concise, ready-to-post social media post about: morning coffee\nTone: friendly\nReturn only the post text.",
  "model": "gpt-4o-mini",
  "created_at": "2026-12-28T12:00:00Z"
}
```

Image items omit `text` and include `image_url`, which is root-relative:

```json
{
  "id": "4b1f0f1e-8c3a-4d55-bf5d-9a2e6a7c8d90",
  "type": "image",
  "image_url": "/fynora-api/v1/content/4b1f0f1e-8c3a-4d55-bf5d-9a2e6a7c8d90/image",
  "prompt": "A red fox in fresh snow, morning light",
  "model": "gpt-image-1",
  "created_at": "2026-12-28T12:05:00Z"
}
```

The server requests 1024x1024 images (`n=1`). It reads `b64_json` when present and otherwise downloads the returned image URL. Images larger than 20 MB are rejected.

### Errors

Errors are JSON: `{"error":"code","message":"text"}`.

| Status | `error` | Cause |
| --- | --- | --- |
| 400 | `invalid_request` | bad JSON, missing/oversized fields, invalid `type` filter |
| 401 | `unauthorized` | missing or wrong API key |
| 404 | `not_found` | unknown route, unknown content id, or item was deleted |
| 413 | `payload_too_large` | request body over 64 KB |
| 502 | `openai_error` | OpenAI returned an error or an unusable response |
| 503 | `openai_not_configured` | `OPENAI_API_KEY` is not set |
| 500 | `storage_error` | could not read or write the content files |

### Example

```bash
curl -X POST 'http://127.0.0.1:8080/fynora-api/v1/content/generate?key=fynora0011' \
  -H 'content-type: application/json' \
  -d '{"type":"text","topic":"morning coffee","tone":"friendly"}'

curl 'http://127.0.0.1:8080/fynora-api/v1/content?key=fynora0011'
curl -H 'x-api-key: fynora0011' 'http://127.0.0.1:8080/fynora-api/v1/content?type=image'
```

### Storage

`DATA_DIR` holds `content.json` and `images/<id>.png`. Writes go to a temp file and are renamed into place. New items go to the front of the list; when more than 200 items exist, the oldest items and their images are removed.

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `HOST` | `0.0.0.0` | Bind address |
| `PORT` | `8080` | Listen port |
| `RUST_LOG` | `info` | tracing filter |
| `DATA_DIR` | `./data` | content JSON and image directory |
| `API_TOKEN` | unset | when set, replaces the keys from `api_keys.json` |
| `OPENAI_API_KEY` | unset | OpenAI secret key; generation returns 503 without it |
| `OPENAI_BASE_URL` | `https://api.openai.com/v1` | OpenAI-compatible API base |
| `OPENAI_TEXT_MODEL` | `gpt-4o-mini` | chat completions model |
| `OPENAI_IMAGE_MODEL` | `gpt-image-1` | image generation model (`dall-e*` also sends `response_format=b64_json`) |

Invalid `PORT` values stop the process at startup.

## Local development

```bash
export OPENAI_API_KEY=sk-...
export DATA_DIR=./data
cargo test
cargo clippy --all-targets -- -D warnings
cargo run --release
curl 'http://127.0.0.1:8080/fynora-api/health?key=fynora0011'
```

Tests use a local mock OpenAI server and temporary data directories; no real OpenAI calls are made. `api_keys.json` is embedded at compile time, so rebuild after editing it. The release profile uses `opt-level = "z"`, LTO, one codegen unit, abort on panic, and stripped symbols. The musl binary is about 3.1 MB (rustls + reqwest); a smoke test showed roughly 2.2 MB RSS at idle.

## Layout

- `src/main.rs` — startup, logging, server loop
- `src/config.rs` — environment parsing
- `src/app.rs` — router under `/fynora-api` with auth layer
- `src/auth.rs` — `api_keys.json` and `API_TOKEN` checks
- `src/state.rs` — shared store and OpenAI client
- `src/content.rs` — content item model and JSON shape
- `src/store.rs` — JSON file store and image files
- `src/openai.rs` — chat completions and image generation client
- `src/error.rs` — JSON error mapping
- `src/routes/` — health, v1, and content handlers
- `src/shutdown.rs` — Ctrl+C and SIGTERM handling
- `api_keys.json` — static API keys compiled into the binary
- `tests/` — route, auth, store, and mock-OpenAI tests
- `deploy/` — systemd unit, remote installer, WSL build helper, deploy script

## Deploy to OCI

Target: `ubuntu@140.245.228.144`, key at `C:\Users\hipradeep\.ssh\oracle_key.pem`.

```powershell
powershell -ExecutionPolicy Bypass -File .\fynora-api\deploy\deploy.ps1 -Port 8080
```

The script:

1. Builds `x86_64-unknown-linux-musl` inside WSL (`Ubuntu` by default) with `deploy/build-wsl.sh`. Without `musl-gcc`, the helper links with Rust's bundled `rust-lld` and the self-contained musl libc; it also points the `ring` C build at `gcc`.
2. Uploads the binary, `fynora-api.service`, and `install-remote.sh` to `~/fynora-api-deploy`.
3. Runs the installer with `sudo -n` on the server.
4. Calls `http://140.245.228.144:<port>/fynora-api/health?key=<ApiKey>` and warns if the public check fails.

Parameters: `-ServerHost`, `-User`, `-Port` (default `8080`), `-BindHost` (default `0.0.0.0`), `-ApiKey` (default `fynora0011`, used for the health check), `-KeyPath`, `-Target`, `-WslDistro`, `-SkipBuild`, `-SkipHealthCheck`.

The key resolves in this order: `-KeyPath`, `%USERPROFILE%\.ssh\oracle_key.pem`, `docs/oci/oci_pen_key/oracle_key.pem`.

WSL build prerequisites:

```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
~/.cargo/bin/rustup target add x86_64-unknown-linux-musl
sudo apt-get install -y build-essential
```

The installer:

- creates the `fynora` system user and group
- installs `/opt/fynora-api/fynora-api` (root-owned, `0755`)
- creates `/var/lib/fynora-api` (`fynora:fynora`, `0750`); the unit also declares `StateDirectory=fynora-api`
- writes `/etc/fynora-api.env` with `HOST`, `PORT`, `DATA_DIR`, `RUST_LOG` (root:`fynora`, `0640`) and preserves existing `OPENAI_API_KEY`, `OPENAI_BASE_URL`, `OPENAI_TEXT_MODEL`, `OPENAI_IMAGE_MODEL`, and `API_TOKEN` lines across reinstalls
- installs and restarts `fynora-api.service`
- polls `http://127.0.0.1:<port>/fynora-api/health?key=<existing API_TOKEN or health key>` for up to 10 seconds

Set the OpenAI key once on the server, then redeploy freely:

```bash
ssh -i ~/.ssh/oracle_key.pem ubuntu@140.245.228.144 \
  "sudo sh -c 'printf \"OPENAI_API_KEY=sk-...\n\" >> /etc/fynora-api.env' && sudo systemctl restart fynora-api"
```

To restrict access to one token, add `API_TOKEN=<token>` to `/etc/fynora-api.env`, restart the service, and pass `-ApiKey <token>` to `deploy.ps1` so its public health check uses the same token.

### Firewall and OCI security list

The service only listens on the VM. To reach `http://140.245.228.144:<port>/fynora-api/...` from outside:

1. Add an ingress rule for TCP `<port>` in the OCI VCN security list or NSG.
2. Allow TCP `<port>` in the VM firewall if `ufw` or `iptables` blocks it.

The unit runs as an unprivileged user and sets `MemoryHigh=96M`, `MemoryMax=192M`, and `MemorySwapMax=64M`. Binding a port below 1024 requires adding `AmbientCapabilities=CAP_NET_BIND_SERVICE` to the unit.

## Server commands

```bash
sudo systemctl status fynora-api
sudo journalctl -u fynora-api -f
sudo systemctl restart fynora-api
```
