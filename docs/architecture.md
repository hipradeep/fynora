# Fynora Architecture

## Workspace Layout

```
fynora/
├── fynora-api/      # Rust HTTP API
├── fynora-mobile/   # Flutter app (Android only)
└── docs/            # Project and OCI documentation
```

## Backend (`fynora-api`)

- **Language**: Rust (axum + tokio, reqwest with rustls)
- **Route Prefix**: `/fynora-api`
- **Public Base URL**: `http://140.245.228.144:<port>/fynora-api`
- **Target Host**: OCI `VM.Standard.E2.1.Micro` (`140.245.228.144`)
  - 1 OCPU (AMD EPYC 7551)
  - 952 MB RAM + 1.0 GB swap (`/swapfile`)
  - Ubuntu 20.04.1 LTS (`x86_64`)
  - 45 GB boot volume (~42 GB free)

Rust compiles to a single native binary with low idle memory usage, which fits the 952 MB RAM limit without needing a JVM or runtime interpreter.

### Endpoint Convention

All API routes sit under `/fynora-api` and require an API key (`?key=`, `x-api-key`, `key`, or `Authorization: Bearer`). Static keys are compiled from `api_keys.json`; `API_TOKEN` overrides them.

- `GET /fynora-api/health` — service status check
- `GET /fynora-api/v1/...` — versioned application endpoints
- `GET/POST/DELETE /fynora-api/v1/content...` — list, fetch, delete, and generate content

### Content Pipeline

- `POST /fynora-api/v1/content/generate` validates `type` (`text` or `image`), optional `topic`, `tone`, and `prompt`.
- Text calls OpenAI chat completions with `OPENAI_TEXT_MODEL` (default `gpt-4o-mini`).
- Images call OpenAI image generations with `OPENAI_IMAGE_MODEL` (default `gpt-image-1`), read `b64_json` or download the returned URL, and store PNG bytes.
- `ContentStore` persists `content.json` and `images/<id>.png` under `DATA_DIR` (production `/var/lib/fynora-api`) and keeps at most 200 items.
- Errors are JSON (`invalid_request`, `unauthorized`, `not_found`, `payload_too_large`, `openai_not_configured`, `openai_error`, `storage_error`).

## Mobile (`fynora-mobile`)

- **Framework**: Flutter
- **Supported Platform**: Android only (`--platforms=android`)
- **Excluded Platforms**: Web and iOS are disabled and must not be generated or configured.
- **API Configuration**: Points to `http://140.245.228.144:<port>/fynora-api` via build-time configuration (`--dart-define=API_BASE_URL=...`) and sends `API_KEY` (default `fynora0011`) as `x-api-key`.
- **Feed and detail**: Home lists content with `All` / `Text` / `Image` filters and a generation bottom sheet; tapping a card opens a detail screen with full content and share actions.
- **Generation**: `POST /fynora-api/v1/content/generate` with a 150 second client timeout for images.
- **Sharing**: Native `MethodChannel` (`com.fynora.mobile/share`) in `MainActivity.kt`. Text goes to X directly or to the X browser intent. Images are downloaded with the API key into `cacheDir/shared/` and shared through `FileProvider` with `ACTION_SEND`. Instagram text sharing copies the caption to the clipboard and opens Instagram; image sharing opens Instagram's share sheet. The app never posts automatically.
