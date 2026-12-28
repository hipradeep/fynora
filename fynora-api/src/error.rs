use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Serialize;

use crate::store::StoreError;

#[derive(Debug)]
pub enum ApiError {
    BadRequest(String),
    Unauthorized,
    PayloadTooLarge,
    NotFound(String),
    NotConfigured,
    Upstream(String),
    Storage(String),
}

#[derive(Debug, Serialize)]
struct ErrorBody<'a> {
    error: &'a str,
    message: &'a str,
}

impl ApiError {
    pub fn bad_request(message: impl Into<String>) -> Self {
        Self::BadRequest(message.into())
    }

    pub fn not_found(message: impl Into<String>) -> Self {
        Self::NotFound(message.into())
    }
}

impl From<StoreError> for ApiError {
    fn from(error: StoreError) -> Self {
        Self::Storage(error.to_string())
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let (status, code, message) = match self {
            Self::BadRequest(message) => (StatusCode::BAD_REQUEST, "invalid_request", message),
            Self::Unauthorized => (
                StatusCode::UNAUTHORIZED,
                "unauthorized",
                "Missing or invalid API token.".to_string(),
            ),
            Self::PayloadTooLarge => (
                StatusCode::PAYLOAD_TOO_LARGE,
                "payload_too_large",
                "Request body is too large.".to_string(),
            ),
            Self::NotFound(message) => (StatusCode::NOT_FOUND, "not_found", message),
            Self::NotConfigured => (
                StatusCode::SERVICE_UNAVAILABLE,
                "openai_not_configured",
                "OPENAI_API_KEY is not set on the server.".to_string(),
            ),
            Self::Upstream(message) => (StatusCode::BAD_GATEWAY, "openai_error", message),
            Self::Storage(message) => (StatusCode::INTERNAL_SERVER_ERROR, "storage_error", message),
        };

        let body = ErrorBody {
            error: code,
            message: message.as_str(),
        };

        (status, Json(body)).into_response()
    }
}
