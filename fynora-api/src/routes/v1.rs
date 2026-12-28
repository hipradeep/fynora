use axum::extract::DefaultBodyLimit;
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::Serialize;

use crate::routes::content;
use crate::routes::health::{SERVICE_NAME, VERSION};
use crate::state::AppState;

pub const API_VERSION: &str = "v1";
pub const MAX_BODY_BYTES: usize = 64 * 1024;

#[derive(Debug, Serialize)]
pub struct PingResponse {
    pub message: &'static str,
}

#[derive(Debug, Serialize)]
pub struct InfoResponse {
    pub service: &'static str,
    pub version: &'static str,
    pub api_version: &'static str,
}

async fn ping() -> Json<PingResponse> {
    Json(PingResponse { message: "pong" })
}

async fn info() -> Json<InfoResponse> {
    Json(InfoResponse {
        service: SERVICE_NAME,
        version: VERSION,
        api_version: API_VERSION,
    })
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/ping", get(ping))
        .route("/info", get(info))
        .route("/content", get(content::list))
        .route("/content/generate", post(content::generate))
        .route("/content/{id}", get(content::get).delete(content::delete))
        .route("/content/{id}/image", get(content::get_image))
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES))
}
