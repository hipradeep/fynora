use std::io::ErrorKind;

use axum::body::Body;
use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::extract::{Path, Query, State};
use axum::http::{header, HeaderValue, StatusCode};
use axum::response::Response;
use axum::Json;
use chrono::Utc;
use serde::Deserialize;
use tokio_util::io::ReaderStream;
use uuid::Uuid;

use crate::app::API_PREFIX;
use crate::content::{ContentItem, ContentType};
use crate::error::ApiError;
use crate::openai::OpenAiError;
use crate::state::AppState;

const MAX_TOPIC_CHARS: usize = 300;
const MAX_TONE_CHARS: usize = 100;
const MAX_PROMPT_CHARS: usize = 2000;
const TEXT_SYSTEM_PROMPT: &str = "You write short social media posts for Fynora. Return only the finished post text with no preamble, quotes, markdown fences, or explanations. Keep it under 120 words.";

#[derive(Debug, Deserialize)]
pub struct GenerateRequest {
    #[serde(rename = "type")]
    pub content_type: ContentType,
    #[serde(default)]
    pub topic: Option<String>,
    #[serde(default)]
    pub tone: Option<String>,
    #[serde(default)]
    pub prompt: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ListQuery {
    #[serde(rename = "type")]
    pub content_type: Option<ContentType>,
}

pub async fn list(
    State(state): State<AppState>,
    query: Result<Query<ListQuery>, QueryRejection>,
) -> Result<Json<Vec<ContentItem>>, ApiError> {
    let Query(query) =
        query.map_err(|_| ApiError::bad_request("`type` must be `text` or `image`."))?;
    Ok(Json(state.store.list(query.content_type).await))
}

pub async fn get(
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> Result<Json<ContentItem>, ApiError> {
    state
        .store
        .get(&id)
        .await
        .map(Json)
        .ok_or_else(|| ApiError::not_found("Content not found."))
}

pub async fn delete(
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> Result<StatusCode, ApiError> {
    if state.store.delete(&id).await? {
        Ok(StatusCode::NO_CONTENT)
    } else {
        Err(ApiError::not_found("Content not found."))
    }
}

pub async fn generate(
    State(state): State<AppState>,
    payload: Result<Json<GenerateRequest>, JsonRejection>,
) -> Result<(StatusCode, Json<ContentItem>), ApiError> {
    let Json(request) = payload.map_err(json_rejection)?;

    let topic = clean(request.topic);
    let tone = clean(request.tone);
    let prompt = clean(request.prompt);

    if let Some(value) = &topic {
        check_chars("topic", value, MAX_TOPIC_CHARS)?;
    }
    if let Some(value) = &tone {
        check_chars("tone", value, MAX_TONE_CHARS)?;
    }
    if let Some(value) = &prompt {
        check_chars("prompt", value, MAX_PROMPT_CHARS)?;
    }
    if prompt.is_none() && topic.is_none() {
        return Err(ApiError::bad_request("`topic` or `prompt` is required."));
    }

    let id = Uuid::new_v4().to_string();
    let created_at = Utc::now();

    match request.content_type {
        ContentType::Text => {
            let instruction = match &prompt {
                Some(prompt) => prompt.clone(),
                None => {
                    let mut instruction = format!(
                        "Write a concise, ready-to-post social media post about: {}",
                        topic.as_deref().unwrap_or_default()
                    );
                    if let Some(tone) = &tone {
                        instruction.push_str(&format!("\nTone: {tone}"));
                    }
                    instruction.push_str("\nReturn only the post text.");
                    instruction
                }
            };

            let text = state
                .openai
                .generate_text(TEXT_SYSTEM_PROMPT, &instruction)
                .await
                .map_err(map_openai_error)?;

            let item = ContentItem {
                id,
                content_type: ContentType::Text,
                text: Some(text),
                image_url: None,
                prompt: instruction,
                model: state.openai.text_model().to_string(),
                created_at,
            };

            state.store.insert(item.clone()).await?;
            Ok((StatusCode::CREATED, Json(item)))
        }
        ContentType::Image => {
            let instruction = match &prompt {
                Some(prompt) => prompt.clone(),
                None => {
                    let mut instruction = format!(
                        "Create a high-quality image about: {}",
                        topic.as_deref().unwrap_or_default()
                    );
                    if let Some(tone) = &tone {
                        instruction.push_str(&format!("\nStyle: {tone}"));
                    }
                    instruction
                }
            };

            let bytes = state
                .openai
                .generate_image(&instruction)
                .await
                .map_err(map_openai_error)?;

            state.store.save_image(&id, &bytes).await?;

            let item = ContentItem {
                id: id.clone(),
                content_type: ContentType::Image,
                text: None,
                image_url: Some(format!("{API_PREFIX}/v1/content/{id}/image")),
                prompt: instruction,
                model: state.openai.image_model().to_string(),
                created_at,
            };

            if let Err(error) = state.store.insert(item.clone()).await {
                state.store.remove_image(&id).await;
                return Err(error.into());
            }

            Ok((StatusCode::CREATED, Json(item)))
        }
    }
}

pub async fn get_image(
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> Result<Response, ApiError> {
    let Some(item) = state.store.get(&id).await else {
        return Err(ApiError::not_found("Content not found."));
    };

    if item.content_type != ContentType::Image {
        return Err(ApiError::not_found("Content has no image."));
    }

    let file = match tokio::fs::File::open(state.store.image_path(&id)).await {
        Ok(file) => file,
        Err(error) if error.kind() == ErrorKind::NotFound => {
            return Err(ApiError::not_found("Image file not found."));
        }
        Err(error) => {
            return Err(ApiError::Storage(format!(
                "could not open image file: {error}"
            )))
        }
    };

    let mut response = Response::new(Body::from_stream(ReaderStream::new(file)));
    *response.status_mut() = StatusCode::OK;
    let headers = response.headers_mut();
    headers.insert(header::CONTENT_TYPE, HeaderValue::from_static("image/png"));
    headers.insert(
        header::CACHE_CONTROL,
        HeaderValue::from_static("public, max-age=31536000, immutable"),
    );
    Ok(response)
}

fn clean(value: Option<String>) -> Option<String> {
    value
        .map(|raw| raw.trim().to_string())
        .filter(|raw| !raw.is_empty())
}

fn check_chars(field: &str, value: &str, max_chars: usize) -> Result<(), ApiError> {
    if value.chars().count() > max_chars {
        Err(ApiError::bad_request(format!(
            "`{field}` must be at most {max_chars} characters."
        )))
    } else {
        Ok(())
    }
}

fn json_rejection(error: JsonRejection) -> ApiError {
    match error.status() {
        StatusCode::UNSUPPORTED_MEDIA_TYPE => {
            ApiError::bad_request("Content-Type must be application/json.")
        }
        StatusCode::PAYLOAD_TOO_LARGE => ApiError::PayloadTooLarge,
        _ => ApiError::bad_request(
            "Request body must be valid JSON with `type` set to `text` or `image`.",
        ),
    }
}

fn map_openai_error(error: OpenAiError) -> ApiError {
    match error {
        OpenAiError::NotConfigured => ApiError::NotConfigured,
        other => {
            tracing::warn!(error = %other, "content generation failed");
            ApiError::Upstream(other.to_string())
        }
    }
}
