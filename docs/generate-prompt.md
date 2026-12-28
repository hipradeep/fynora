# Project Generation Prompt

Use the prompt below to generate the `fynora-api` Rust backend and `fynora-mobile` Android-only Flutter app.

```text
Build the Fynora project in this workspace with two components:

1. `fynora-api/` (Rust)
- Create a Rust HTTP API using `axum` and `tokio`.
- Mount all routes under `/fynora-api` (start with `GET /fynora-api/health` returning JSON status and version, plus `GET /fynora-api/v1/...` routes).
- Read bind host (`0.0.0.0`) and port (`PORT`, default `8080`) from environment variables so the public endpoint is `http://140.245.228.144:<port>/fynora-api/...`.
- Keep memory usage low for an OCI `VM.Standard.E2.1.Micro` instance (952 MB RAM, Ubuntu 20.04 x86_64).
- Include a `systemd` unit file and a PowerShell deploy script that builds/uploads to `ubuntu@140.245.228.144` using `C:\Users\hipradeep\.ssh\oracle_key.pem` (or `ssh -i oracle_key.pem ubuntu@140.245.228.144`).

2. `fynora-mobile/` (Flutter — Android only)
- Initialize a Flutter app targeting Android only (`flutter create --platforms=android`). Do NOT create or configure `web/`, `ios/`, `windows/`, `macos/`, or `linux/` targets.
- Configure the API client base URL via `--dart-define=API_BASE_URL=http://140.245.228.144:<port>/fynora-api` with a clean fallback constant.
- Add a startup/health check screen that calls `GET /fynora-api/health` and displays connection status.
- Do not run `flutter` CLI commands unless explicitly asked.

3. Content & Code Rules
- Apply `remove_ai_slop` writing style to all docs, READMEs, and comments: direct, factual, concise, no filler, no marketing buzzwords.
- Keep functions small and modular.
```
