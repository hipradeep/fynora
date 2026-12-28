use axum::http::StatusCode;
use axum::middleware;
use axum::response::IntoResponse;
use axum::routing::get;
use axum::{Json, Router};
use serde::Serialize;

use crate::auth;
use crate::routes::{health, v1};
use crate::state::AppState;

pub const API_PREFIX: &str = "/fynora-api";

#[derive(Debug, Serialize)]
struct NotFoundResponse {
    error: &'static str,
}

async fn not_found() -> impl IntoResponse {
    (
        StatusCode::NOT_FOUND,
        Json(NotFoundResponse { error: "not_found" }),
    )
}

pub fn router(state: AppState) -> Router {
    let api = Router::new()
        .route("/health", get(health::health))
        .nest("/v1", v1::router())
        .route_layer(middleware::from_fn_with_state(
            state.clone(),
            auth::require_token,
        ))
        .fallback(not_found);

    Router::new()
        .nest(API_PREFIX, api)
        .fallback(not_found)
        .with_state(state)
}
