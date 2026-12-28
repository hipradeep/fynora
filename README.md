# Fynora

Workspace for the Fynora Android app and its HTTP API. The API generates text and image content with OpenAI, stores it, and serves it to the app. The app lists that content, opens a detail view on tap, and shares posts with X and Instagram.

## Layout

- `fynora-api/` — Rust HTTP API (axum + tokio), deployed as a systemd service on OCI.
- `fynora-mobile/` — Flutter app, Android only.
- `docs/` — architecture and OCI notes.

## Endpoints

Public base URL: `http://140.245.228.144:<port>/fynora-api`

All routes require a key via `?key=`, `x-api-key`, `key` header, or `Authorization: Bearer`. Static keys live in `fynora-api/api_keys.json`; the default used by the app and deploy health check is `fynora0011`. Setting `API_TOKEN` in the server environment replaces the static keys.

- `GET /fynora-api/health` — status, service name, version
- `GET /fynora-api/v1/ping` — liveness probe
- `GET /fynora-api/v1/info` — service and API version
- `GET /fynora-api/v1/content?type=text|image` — generated content, newest first
- `GET /fynora-api/v1/content/{id}` — one item
- `DELETE /fynora-api/v1/content/{id}` — delete an item
- `POST /fynora-api/v1/content/generate` — generate `text` or `image` content
- `GET /fynora-api/v1/content/{id}/image` — image bytes

Default port is `8080`.

## Build and run

API (details in `fynora-api/README.md`):

```bash
cd fynora-api
export OPENAI_API_KEY=sk-...
cargo run --release
curl 'http://127.0.0.1:8080/fynora-api/health?key=fynora0011'
```

Mobile (details in `fynora-mobile/README.md`):

```powershell
cd fynora-mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=http://140.245.228.144:8080/fynora-api --dart-define=API_KEY=fynora0011
```

## Deploy

```powershell
powershell -ExecutionPolicy Bypass -File .\fynora-api\deploy\deploy.ps1 -Port 8080
```

Requires Rust and `build-essential` (gcc) in WSL (Ubuntu) and the SSH key at `C:\Users\hipradeep\.ssh\oracle_key.pem`. Open TCP `8080` (or the chosen port) in the OCI security list before using the public URL. The installer preserves `OPENAI_API_KEY`, `API_TOKEN`, and model overrides already present in `/etc/fynora-api.env`; content data lives in `/var/lib/fynora-api`.
