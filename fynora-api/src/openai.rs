use std::fmt;
use std::time::Duration;

use base64::engine::general_purpose::STANDARD;
use base64::Engine as _;
use serde::Deserialize;
use serde_json::{json, Value};

use crate::config::OpenAiConfig;

const REQUEST_TIMEOUT_SECONDS: u64 = 120;
const CONNECT_TIMEOUT_SECONDS: u64 = 10;
const MAX_TEXT_TOKENS: u32 = 400;
const MAX_IMAGE_BYTES: usize = 20 * 1024 * 1024;
const MAX_ERROR_CHARS: usize = 300;

#[derive(Debug)]
pub enum OpenAiError {
    NotConfigured,
    Request(String),
    Api { status: u16, message: String },
    InvalidResponse(String),
}

impl fmt::Display for OpenAiError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::NotConfigured => write!(formatter, "OPENAI_API_KEY is not set"),
            Self::Request(message) => write!(formatter, "OpenAI request failed: {message}"),
            Self::Api { status, message } => {
                write!(formatter, "OpenAI returned HTTP {status}: {message}")
            }
            Self::InvalidResponse(message) => {
                write!(formatter, "invalid OpenAI response: {message}")
            }
        }
    }
}

impl std::error::Error for OpenAiError {}

pub struct OpenAiClient {
    http: reqwest::Client,
    api_key: Option<String>,
    base_url: String,
    text_model: String,
    image_model: String,
}

#[derive(serde::Serialize)]
struct ChatRequest<'a> {
    model: &'a str,
    messages: Vec<ChatMessage<'a>>,
    max_completion_tokens: u32,
}

#[derive(serde::Serialize)]
struct ChatMessage<'a> {
    role: &'a str,
    content: &'a str,
}

#[derive(Deserialize)]
struct ChatResponse {
    choices: Vec<ChatChoice>,
}

#[derive(Deserialize)]
struct ChatChoice {
    message: ChatMessageContent,
}

#[derive(Deserialize)]
struct ChatMessageContent {
    content: Option<String>,
}

#[derive(Deserialize)]
struct ImageResponse {
    data: Vec<ImageDatum>,
}

#[derive(Deserialize)]
struct ImageDatum {
    b64_json: Option<String>,
    url: Option<String>,
}

impl OpenAiClient {
    pub fn new(config: &OpenAiConfig) -> Result<Self, OpenAiError> {
        let http = reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(CONNECT_TIMEOUT_SECONDS))
            .timeout(Duration::from_secs(REQUEST_TIMEOUT_SECONDS))
            .build()
            .map_err(|error| OpenAiError::Request(error.to_string()))?;

        Ok(Self {
            http,
            api_key: config.api_key.clone(),
            base_url: config.base_url.trim_end_matches('/').to_string(),
            text_model: config.text_model.clone(),
            image_model: config.image_model.clone(),
        })
    }

    pub fn text_model(&self) -> &str {
        &self.text_model
    }

    pub fn image_model(&self) -> &str {
        &self.image_model
    }

    pub async fn generate_text(&self, system: &str, user: &str) -> Result<String, OpenAiError> {
        let api_key = self.api_key()?;
        let body = ChatRequest {
            model: &self.text_model,
            messages: vec![
                ChatMessage {
                    role: "system",
                    content: system,
                },
                ChatMessage {
                    role: "user",
                    content: user,
                },
            ],
            max_completion_tokens: MAX_TEXT_TOKENS,
        };

        let response = self
            .http
            .post(format!("{}/chat/completions", self.base_url))
            .bearer_auth(api_key)
            .json(&body)
            .send()
            .await
            .map_err(|error| OpenAiError::Request(error.to_string()))?;

        let response = self.check_status(response).await?;
        let parsed: ChatResponse = response
            .json()
            .await
            .map_err(|error| OpenAiError::InvalidResponse(error.to_string()))?;

        let text = parsed
            .choices
            .into_iter()
            .next()
            .and_then(|choice| choice.message.content)
            .map(|value| value.trim().to_string())
            .unwrap_or_default();

        if text.is_empty() {
            return Err(OpenAiError::InvalidResponse(
                "no text in response".to_string(),
            ));
        }

        Ok(text)
    }

    pub async fn generate_image(&self, prompt: &str) -> Result<Vec<u8>, OpenAiError> {
        let api_key = self.api_key()?;
        let mut body = json!({
            "model": self.image_model,
            "prompt": prompt,
            "n": 1,
            "size": "1024x1024",
        });

        if self.image_model.starts_with("dall-e") {
            body["response_format"] = json!("b64_json");
        }

        let response = self
            .http
            .post(format!("{}/images/generations", self.base_url))
            .bearer_auth(api_key)
            .json(&body)
            .send()
            .await
            .map_err(|error| OpenAiError::Request(error.to_string()))?;

        let response = self.check_status(response).await?;
        let parsed: ImageResponse = response
            .json()
            .await
            .map_err(|error| OpenAiError::InvalidResponse(error.to_string()))?;

        let image = parsed
            .data
            .into_iter()
            .next()
            .ok_or_else(|| OpenAiError::InvalidResponse("no image in response".to_string()))?;

        let bytes = match (image.b64_json, image.url) {
            (Some(encoded), _) => decode_base64(&encoded)?,
            (None, Some(url)) => self.download_image(&url).await?,
            (None, None) => {
                return Err(OpenAiError::InvalidResponse(
                    "image has no data".to_string(),
                ))
            }
        };

        if bytes.is_empty() {
            return Err(OpenAiError::InvalidResponse("image is empty".to_string()));
        }

        if bytes.len() > MAX_IMAGE_BYTES {
            return Err(OpenAiError::InvalidResponse(
                "image exceeds 20 MB limit".to_string(),
            ));
        }

        Ok(bytes)
    }

    fn api_key(&self) -> Result<&str, OpenAiError> {
        self.api_key
            .as_deref()
            .filter(|key| !key.is_empty())
            .ok_or(OpenAiError::NotConfigured)
    }

    async fn check_status(
        &self,
        response: reqwest::Response,
    ) -> Result<reqwest::Response, OpenAiError> {
        let status = response.status();
        if status.is_success() {
            return Ok(response);
        }

        let body = response.text().await.unwrap_or_default();
        let message = extract_error_message(&body).unwrap_or_else(|| {
            if body.trim().is_empty() {
                format!("HTTP {}", status.as_u16())
            } else {
                truncate(body.trim(), MAX_ERROR_CHARS)
            }
        });

        Err(OpenAiError::Api {
            status: status.as_u16(),
            message,
        })
    }

    async fn download_image(&self, url: &str) -> Result<Vec<u8>, OpenAiError> {
        let response = self
            .http
            .get(url)
            .send()
            .await
            .map_err(|error| OpenAiError::Request(error.to_string()))?;
        let response = self.check_status(response).await?;
        let bytes = response
            .bytes()
            .await
            .map_err(|error| OpenAiError::Request(error.to_string()))?;
        Ok(bytes.to_vec())
    }
}

fn decode_base64(value: &str) -> Result<Vec<u8>, OpenAiError> {
    STANDARD
        .decode(value.trim())
        .map_err(|error| OpenAiError::InvalidResponse(format!("invalid base64 image: {error}")))
}

fn extract_error_message(body: &str) -> Option<String> {
    let value: Value = serde_json::from_str(body).ok()?;
    value
        .pointer("/error/message")
        .and_then(Value::as_str)
        .map(|message| truncate(message, MAX_ERROR_CHARS))
}

fn truncate(value: &str, max_chars: usize) -> String {
    if value.chars().count() <= max_chars {
        return value.to_string();
    }

    let mut truncated: String = value.chars().take(max_chars).collect();
    truncated.push_str("...");
    truncated
}
