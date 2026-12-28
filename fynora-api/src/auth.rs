use std::sync::OnceLock;

use axum::extract::{Request, State};
use axum::http::header::AUTHORIZATION;
use axum::middleware::Next;
use axum::response::Response;
use serde::Deserialize;

use crate::error::ApiError;
use crate::state::AppState;

const API_KEYS_JSON: &str = include_str!("../api_keys.json");

#[derive(Deserialize)]
struct ApiKeysFile {
    keys: Vec<String>,
}

fn static_keys() -> &'static [String] {
    static KEYS: OnceLock<Vec<String>> = OnceLock::new();
    KEYS.get_or_init(|| {
        serde_json::from_str::<ApiKeysFile>(API_KEYS_JSON)
            .expect("api_keys.json must be valid JSON")
            .keys
    })
}

fn query_key(query: Option<&str>) -> Option<&str> {
    query?
        .split('&')
        .filter_map(|pair| pair.split_once('='))
        .find_map(|(k, v)| (k == "key").then_some(v))
}

fn header_key(request: &Request) -> Option<&str> {
    let headers = request.headers();
    headers
        .get("x-api-key")
        .or_else(|| headers.get("key"))
        .and_then(|value| value.to_str().ok())
        .or_else(|| {
            headers
                .get(AUTHORIZATION)
                .and_then(|value| value.to_str().ok())
                .and_then(|value| value.strip_prefix("Bearer "))
        })
}

fn is_authorized(state: &AppState, provided: &str) -> bool {
    match state.api_token.as_deref() {
        Some(expected) => provided == expected,
        None => static_keys().iter().any(|key| key == provided),
    }
}

pub async fn require_token(
    State(state): State<AppState>,
    request: Request,
    next: Next,
) -> Result<Response, ApiError> {
    let provided = query_key(request.uri().query()).or_else(|| header_key(&request));

    match provided {
        Some(token) if is_authorized(&state, token) => Ok(next.run(request).await),
        _ => Err(ApiError::Unauthorized),
    }
}
