#![allow(dead_code)]

use std::path::PathBuf;

use axum::body::Body;
use axum::http::{header, Method, Request, StatusCode};
use fynora_api::app;
use fynora_api::config::{Config, OpenAiConfig};
use fynora_api::state::AppState;
use http_body_util::BodyExt;
use serde_json::Value;
use tempfile::TempDir;
use tower::ServiceExt;

pub struct TestApp {
    router: axum::Router,
    dir: TempDir,
}

impl TestApp {
    pub async fn new(
        openai_base_url: impl Into<String>,
        api_key: Option<&str>,
        api_token: Option<&str>,
    ) -> Self {
        let dir = tempfile::tempdir().expect("temp dir");
        let config = Config {
            host: "127.0.0.1".to_string(),
            port: 0,
            data_dir: dir.path().to_path_buf(),
            api_token: api_token.map(str::to_string),
            openai: OpenAiConfig {
                api_key: api_key.map(str::to_string),
                base_url: openai_base_url.into(),
                text_model: "test-text-model".to_string(),
                image_model: "gpt-image-test".to_string(),
            },
        };

        let state = AppState::new(&config).await.expect("app state");
        Self {
            router: app::router(state),
            dir,
        }
    }

    pub fn data_dir(&self) -> PathBuf {
        self.dir.path().to_path_buf()
    }

    pub async fn send(
        &self,
        method: Method,
        uri: &str,
        body: Option<Value>,
        token: Option<&str>,
    ) -> TestResponse {
        let mut builder = Request::builder().method(method).uri(uri);
        if body.is_some() {
            builder = builder.header(header::CONTENT_TYPE, "application/json");
        }
        if let Some(token) = token {
            builder = builder.header(header::AUTHORIZATION, format!("Bearer {token}"));
        }

        let body = body
            .map(|value| Body::from(value.to_string()))
            .unwrap_or_else(Body::empty);

        let response = self
            .router
            .clone()
            .oneshot(builder.body(body).expect("valid request"))
            .await
            .expect("router responds");

        let status = response.status();
        let content_type = response
            .headers()
            .get(header::CONTENT_TYPE)
            .and_then(|value| value.to_str().ok())
            .map(str::to_string);
        let body = response
            .into_body()
            .collect()
            .await
            .expect("body is readable")
            .to_bytes()
            .to_vec();

        TestResponse {
            status,
            content_type,
            body,
        }
    }
}

pub struct TestResponse {
    pub status: StatusCode,
    pub content_type: Option<String>,
    pub body: Vec<u8>,
}

impl TestResponse {
    pub fn json(&self) -> Value {
        serde_json::from_slice(&self.body).unwrap_or(Value::Null)
    }
}
