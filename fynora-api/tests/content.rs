mod common;

use std::sync::{Arc, Mutex};

use axum::body::Bytes;
use axum::extract::State;
use axum::http::header::{AUTHORIZATION, CONTENT_TYPE, HOST};
use axum::http::{HeaderMap, Method, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use base64::engine::general_purpose::STANDARD;
use base64::Engine as _;
use common::{TestApp, TestResponse};
use serde_json::{json, Value};

const API_KEY: &str = "fynora0011";
const DOWNLOADED_IMAGE: &[u8] = b"\x89PNG\r\n\x1a\nfrom-url";
const TEXT_PROMPT_PREFIX: &str =
    "Write a concise, ready-to-post social media post about: morning coffee";

#[derive(Clone, Default)]
struct Recorded {
    requests: Arc<Mutex<Vec<RecordedRequest>>>,
}

#[derive(Debug, Clone)]
struct RecordedRequest {
    path: String,
    authorization: Option<String>,
    content_type: Option<String>,
    body: String,
}

#[derive(Clone)]
struct MockOpenAi {
    recorded: Recorded,
    behavior: Behavior,
}

#[derive(Clone)]
enum Behavior {
    TextOk(String),
    TextHttpError { status: StatusCode, body: Value },
    ImageBase64(String),
    ImageUrl,
    ImageHttpError { status: StatusCode, body: Value },
}

impl MockOpenAi {
    fn record(&self, path: &str, headers: &HeaderMap, body: &Bytes) {
        self.recorded
            .requests
            .lock()
            .expect("mock lock")
            .push(RecordedRequest {
                path: path.to_string(),
                authorization: headers
                    .get(AUTHORIZATION)
                    .and_then(|value| value.to_str().ok())
                    .map(str::to_string),
                content_type: headers
                    .get(CONTENT_TYPE)
                    .and_then(|value| value.to_str().ok())
                    .map(str::to_string),
                body: String::from_utf8_lossy(body).into_owned(),
            });
    }

    fn requests(&self) -> Vec<RecordedRequest> {
        self.recorded.requests.lock().expect("mock lock").clone()
    }
}

async fn chat_handler(
    State(state): State<MockOpenAi>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    state.record("/chat/completions", &headers, &body);
    match &state.behavior {
        Behavior::TextOk(reply) => Json(json!({
            "choices": [{"message": {"role": "assistant", "content": reply}}]
        }))
        .into_response(),
        Behavior::TextHttpError { status, body } => (*status, Json(body.clone())).into_response(),
        _ => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({"error": {"message": "unexpected chat completion call"}})),
        )
            .into_response(),
    }
}

async fn image_handler(
    State(state): State<MockOpenAi>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    state.record("/images/generations", &headers, &body);
    match &state.behavior {
        Behavior::ImageBase64(data) => Json(json!({"data": [{"b64_json": data}]})).into_response(),
        Behavior::ImageUrl => {
            let host = headers
                .get(HOST)
                .and_then(|value| value.to_str().ok())
                .unwrap_or("127.0.0.1");
            Json(json!({"data": [{"url": format!("http://{host}/image.png")}]})).into_response()
        }
        Behavior::ImageHttpError { status, body } => (*status, Json(body.clone())).into_response(),
        _ => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({"error": {"message": "unexpected image generation call"}})),
        )
            .into_response(),
    }
}

async fn download_handler(State(state): State<MockOpenAi>, headers: HeaderMap) -> Response {
    state.record("/image.png", &headers, &Bytes::new());
    (
        StatusCode::OK,
        [(CONTENT_TYPE, "image/png")],
        DOWNLOADED_IMAGE,
    )
        .into_response()
}

async fn spawn_mock(behavior: Behavior) -> (String, MockOpenAi) {
    let mock = MockOpenAi {
        recorded: Recorded::default(),
        behavior,
    };
    let router = Router::new()
        .route("/chat/completions", post(chat_handler))
        .route("/images/generations", post(image_handler))
        .route("/image.png", get(download_handler))
        .with_state(mock.clone());

    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .expect("bind mock");
    let addr = listener.local_addr().expect("mock address");

    tokio::spawn(async move {
        let _ = axum::serve(listener, router).await;
    });

    (format!("http://{addr}"), mock)
}

async fn send(app: &TestApp, method: Method, uri: &str, body: Option<Value>) -> TestResponse {
    app.send(method, uri, body, Some(API_KEY)).await
}

#[tokio::test]
async fn generates_text_and_lists_it() {
    let (base_url, mock) = spawn_mock(Behavior::TextOk("  Hello from GPT  ".to_string())).await;
    let app = TestApp::new(&base_url, Some("test-key"), None).await;

    let unauthorized = app
        .send(Method::GET, "/fynora-api/v1/content", None, None)
        .await;
    assert_eq!(unauthorized.status, StatusCode::UNAUTHORIZED);

    let created = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "text", "topic": "morning coffee", "tone": "friendly"})),
    )
    .await;

    assert_eq!(created.status, StatusCode::CREATED);
    let body = created.json();
    let id = body["id"].as_str().expect("id").to_string();
    let expected_prompt =
        format!("{TEXT_PROMPT_PREFIX}\nTone: friendly\nReturn only the post text.");

    assert_eq!(body["type"], "text");
    assert_eq!(body["text"], "Hello from GPT");
    assert!(body.get("image_url").is_none());
    assert_eq!(body["prompt"], expected_prompt);
    assert_eq!(body["model"], "test-text-model");
    assert!(body["created_at"].is_string());

    let requests = mock.requests();
    assert_eq!(requests.len(), 1);
    assert_eq!(requests[0].path, "/chat/completions");
    assert_eq!(
        requests[0].authorization.as_deref(),
        Some("Bearer test-key")
    );
    assert_eq!(
        requests[0].content_type.as_deref(),
        Some("application/json")
    );

    let upstream: Value = serde_json::from_str(&requests[0].body).expect("json body");
    assert_eq!(upstream["model"], "test-text-model");
    assert_eq!(upstream["max_completion_tokens"], 400);
    assert_eq!(upstream["messages"][0]["role"], "system");
    assert_eq!(upstream["messages"][1]["role"], "user");
    assert_eq!(upstream["messages"][1]["content"], expected_prompt);

    let listed = send(&app, Method::GET, "/fynora-api/v1/content", None).await;
    assert_eq!(listed.status, StatusCode::OK);
    let items = listed.json();
    assert_eq!(items.as_array().expect("array").len(), 1);
    assert_eq!(items[0]["id"], id);

    let texts = send(&app, Method::GET, "/fynora-api/v1/content?type=text", None).await;
    assert_eq!(texts.json().as_array().expect("array").len(), 1);
    let images = send(&app, Method::GET, "/fynora-api/v1/content?type=image", None).await;
    assert!(images.json().as_array().expect("array").is_empty());

    let fetched = send(
        &app,
        Method::GET,
        &format!("/fynora-api/v1/content/{id}"),
        None,
    )
    .await;
    assert_eq!(fetched.status, StatusCode::OK);
    assert_eq!(fetched.json()["text"], "Hello from GPT");

    let image = send(
        &app,
        Method::GET,
        &format!("/fynora-api/v1/content/{id}/image"),
        None,
    )
    .await;
    assert_eq!(image.status, StatusCode::NOT_FOUND);

    let deleted = send(
        &app,
        Method::DELETE,
        &format!("/fynora-api/v1/content/{id}"),
        None,
    )
    .await;
    assert_eq!(deleted.status, StatusCode::NO_CONTENT);
    assert!(deleted.body.is_empty());

    let missing = send(
        &app,
        Method::GET,
        &format!("/fynora-api/v1/content/{id}"),
        None,
    )
    .await;
    assert_eq!(missing.status, StatusCode::NOT_FOUND);
    assert_eq!(missing.json()["error"], "not_found");

    let invalid_filter = send(&app, Method::GET, "/fynora-api/v1/content?type=video", None).await;
    assert_eq!(invalid_filter.status, StatusCode::BAD_REQUEST);
    assert_eq!(invalid_filter.json()["error"], "invalid_request");
}

#[tokio::test]
async fn generates_image_from_base64_and_serves_it() {
    let image_bytes = b"\x89PNG\r\n\x1a\nfrom-base64".to_vec();
    let (base_url, mock) = spawn_mock(Behavior::ImageBase64(STANDARD.encode(&image_bytes))).await;
    let app = TestApp::new(&base_url, Some("test-key"), None).await;

    let created = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "image", "prompt": "A red fox in snow"})),
    )
    .await;

    assert_eq!(created.status, StatusCode::CREATED);
    let body = created.json();
    let id = body["id"].as_str().expect("id").to_string();
    let expected_url = format!("/fynora-api/v1/content/{id}/image");

    assert_eq!(body["type"], "image");
    assert!(body.get("text").is_none());
    assert_eq!(body["image_url"], expected_url);
    assert_eq!(body["prompt"], "A red fox in snow");
    assert_eq!(body["model"], "gpt-image-test");

    let requests = mock.requests();
    assert_eq!(requests.len(), 1);
    assert_eq!(requests[0].path, "/images/generations");
    assert_eq!(
        requests[0].authorization.as_deref(),
        Some("Bearer test-key")
    );

    let upstream: Value = serde_json::from_str(&requests[0].body).expect("json body");
    assert_eq!(upstream["model"], "gpt-image-test");
    assert_eq!(upstream["prompt"], "A red fox in snow");
    assert_eq!(upstream["n"], 1);
    assert_eq!(upstream["size"], "1024x1024");
    assert!(upstream.get("response_format").is_none());

    let missing_key = app.send(Method::GET, &expected_url, None, None).await;
    assert_eq!(missing_key.status, StatusCode::UNAUTHORIZED);

    let image = send(&app, Method::GET, &expected_url, None).await;
    assert_eq!(image.status, StatusCode::OK);
    assert_eq!(image.content_type.as_deref(), Some("image/png"));
    assert_eq!(image.body, image_bytes);

    assert!(app
        .data_dir()
        .join("images")
        .join(format!("{id}.png"))
        .exists());

    let listed = send(&app, Method::GET, "/fynora-api/v1/content?type=image", None).await;
    assert_eq!(listed.json().as_array().expect("array").len(), 1);
}

#[tokio::test]
async fn downloads_image_when_openai_returns_url() {
    let (base_url, mock) = spawn_mock(Behavior::ImageUrl).await;
    let app = TestApp::new(&base_url, Some("test-key"), None).await;

    let created = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "image", "topic": "sunset", "tone": "warm"})),
    )
    .await;

    assert_eq!(created.status, StatusCode::CREATED);
    let body = created.json();
    assert_eq!(
        body["prompt"],
        "Create a high-quality image about: sunset\nStyle: warm"
    );
    let image_url = body["image_url"].as_str().expect("image_url");

    let image = send(&app, Method::GET, image_url, None).await;
    assert_eq!(image.status, StatusCode::OK);
    assert_eq!(image.body, DOWNLOADED_IMAGE.to_vec());

    let requests = mock.requests();
    assert_eq!(requests.len(), 2);
    assert_eq!(requests[0].path, "/images/generations");
    assert_eq!(requests[1].path, "/image.png");
    assert_eq!(requests[1].authorization, None);
}

#[tokio::test]
async fn maps_openai_text_errors_to_502() {
    let (base_url, _mock) = spawn_mock(Behavior::TextHttpError {
        status: StatusCode::TOO_MANY_REQUESTS,
        body: json!({"error": {"message": "Rate limit reached"}}),
    })
    .await;
    let app = TestApp::new(&base_url, Some("test-key"), None).await;

    let response = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "text", "topic": "coffee"})),
    )
    .await;

    assert_eq!(response.status, StatusCode::BAD_GATEWAY);
    let body = response.json();
    assert_eq!(body["error"], "openai_error");
    let message = body["message"].as_str().expect("message");
    assert!(message.contains("429"));
    assert!(message.contains("Rate limit reached"));

    let listed = send(&app, Method::GET, "/fynora-api/v1/content", None).await;
    assert!(listed.json().as_array().expect("array").is_empty());
}

#[tokio::test]
async fn maps_openai_image_errors_to_502_without_saving_image() {
    let (base_url, _mock) = spawn_mock(Behavior::ImageHttpError {
        status: StatusCode::BAD_REQUEST,
        body: json!({"error": {"message": "Your request was rejected by the safety system"}}),
    })
    .await;
    let app = TestApp::new(&base_url, Some("test-key"), None).await;

    let response = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "image", "prompt": "test"})),
    )
    .await;

    assert_eq!(response.status, StatusCode::BAD_GATEWAY);
    let body = response.json();
    assert_eq!(body["error"], "openai_error");
    assert!(body["message"]
        .as_str()
        .expect("message")
        .contains("safety system"));

    let mut entries = tokio::fs::read_dir(app.data_dir().join("images"))
        .await
        .expect("images dir");
    assert!(entries.next_entry().await.expect("entry").is_none());

    let listed = send(&app, Method::GET, "/fynora-api/v1/content", None).await;
    assert!(listed.json().as_array().expect("array").is_empty());
}

#[tokio::test]
async fn returns_503_when_openai_key_is_missing() {
    let (base_url, mock) = spawn_mock(Behavior::TextOk("unused".to_string())).await;
    let app = TestApp::new(&base_url, None, None).await;

    let text = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "text", "topic": "coffee"})),
    )
    .await;
    assert_eq!(text.status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(text.json()["error"], "openai_not_configured");

    let image = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "image", "prompt": "coffee"})),
    )
    .await;
    assert_eq!(image.status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(image.json()["error"], "openai_not_configured");

    assert!(mock.requests().is_empty());
    let listed = send(&app, Method::GET, "/fynora-api/v1/content", None).await;
    assert!(listed.json().as_array().expect("array").is_empty());
}

#[tokio::test]
async fn validates_generate_requests() {
    let app = TestApp::new("http://127.0.0.1:9", None, None).await;
    let cases: [(Value, &str); 6] = [
        (json!({"type": "text"}), "topic"),
        (
            json!({"type": "text", "topic": "   ", "tone": "friendly"}),
            "topic",
        ),
        (
            json!({"type": "text", "prompt": "x".repeat(2001)}),
            "prompt",
        ),
        (
            json!({"type": "image", "prompt": "ok", "tone": "x".repeat(101)}),
            "tone",
        ),
        (json!({"type": "text", "topic": "x".repeat(301)}), "topic"),
        (json!({"type": "video", "prompt": "ok"}), "valid JSON"),
    ];

    for (payload, expected) in cases {
        let response = send(
            &app,
            Method::POST,
            "/fynora-api/v1/content/generate",
            Some(payload),
        )
        .await;
        assert_eq!(response.status, StatusCode::BAD_REQUEST);
        let body = response.json();
        assert_eq!(body["error"], "invalid_request");
        let message = body["message"].as_str().expect("message");
        assert!(
            message.contains(expected),
            "expected {expected:?} in {message:?}"
        );
    }

    let oversized = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({"type": "text", "prompt": "x".repeat(70_000)})),
    )
    .await;
    assert_eq!(oversized.status, StatusCode::PAYLOAD_TOO_LARGE);
    assert_eq!(oversized.json()["error"], "payload_too_large");

    let at_limit = send(
        &app,
        Method::POST,
        "/fynora-api/v1/content/generate",
        Some(json!({
            "type": "text",
            "topic": "x".repeat(300),
            "tone": "y".repeat(100),
            "prompt": "z".repeat(2000),
        })),
    )
    .await;
    assert_eq!(at_limit.status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(at_limit.json()["error"], "openai_not_configured");
}
