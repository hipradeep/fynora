mod common;

use axum::http::{Method, StatusCode};
use common::TestApp;

async fn app() -> TestApp {
    TestApp::new("http://127.0.0.1:9", None, None).await
}

#[tokio::test]
async fn health_returns_status_and_version() {
    let app = app().await;
    let response = app
        .send(Method::GET, "/fynora-api/health?key=fynora0011", None, None)
        .await;
    let body = response.json();

    assert_eq!(response.status, StatusCode::OK);
    assert_eq!(body["status"], "ok");
    assert_eq!(body["service"], "fynora-api");
    assert_eq!(body["version"], env!("CARGO_PKG_VERSION"));
}

#[tokio::test]
async fn v1_ping_returns_pong() {
    let app = app().await;
    let response = app
        .send(
            Method::GET,
            "/fynora-api/v1/ping?key=fynora0011",
            None,
            None,
        )
        .await;

    assert_eq!(response.status, StatusCode::OK);
    assert_eq!(response.json()["message"], "pong");
}

#[tokio::test]
async fn v1_info_reports_api_version() {
    let app = app().await;
    let response = app
        .send(
            Method::GET,
            "/fynora-api/v1/info?key=fynora0011",
            None,
            None,
        )
        .await;
    let body = response.json();

    assert_eq!(response.status, StatusCode::OK);
    assert_eq!(body["service"], "fynora-api");
    assert_eq!(body["version"], env!("CARGO_PKG_VERSION"));
    assert_eq!(body["api_version"], "v1");
}

#[tokio::test]
async fn unknown_route_returns_json_404() {
    let app = app().await;
    let response = app
        .send(
            Method::GET,
            "/fynora-api/missing?key=fynora0011",
            None,
            None,
        )
        .await;

    assert_eq!(response.status, StatusCode::NOT_FOUND);
    assert_eq!(response.json()["error"], "not_found");
}

#[tokio::test]
async fn routes_require_prefix() {
    let app = app().await;
    let response = app
        .send(Method::GET, "/health?key=fynora0011", None, None)
        .await;

    assert_eq!(response.status, StatusCode::NOT_FOUND);
    assert_eq!(response.json()["error"], "not_found");
}

#[tokio::test]
async fn api_requires_default_key_in_url_or_header() {
    let app = app().await;

    let missing = app
        .send(Method::GET, "/fynora-api/health", None, None)
        .await;
    assert_eq!(missing.status, StatusCode::UNAUTHORIZED);
    assert_eq!(missing.json()["error"], "unauthorized");

    let wrong = app
        .send(Method::GET, "/fynora-api/v1/ping?key=wrong", None, None)
        .await;
    assert_eq!(wrong.status, StatusCode::UNAUTHORIZED);

    let via_bearer = app
        .send(Method::GET, "/fynora-api/v1/ping", None, Some("fynora0011"))
        .await;
    assert_eq!(via_bearer.status, StatusCode::OK);
    assert_eq!(via_bearer.json()["message"], "pong");

    let via_second_key = app
        .send(
            Method::GET,
            "/fynora-api/v1/ping?key=fynora0022",
            None,
            None,
        )
        .await;
    assert_eq!(via_second_key.status, StatusCode::OK);
    assert_eq!(via_second_key.json()["message"], "pong");
}

#[tokio::test]
async fn v1_requires_bearer_token_when_configured() {
    let app = TestApp::new("http://127.0.0.1:9", None, Some("secret")).await;

    let missing = app
        .send(Method::GET, "/fynora-api/v1/ping", None, None)
        .await;
    assert_eq!(missing.status, StatusCode::UNAUTHORIZED);
    assert_eq!(missing.json()["error"], "unauthorized");

    let wrong = app
        .send(Method::GET, "/fynora-api/v1/ping", None, Some("nope"))
        .await;
    assert_eq!(wrong.status, StatusCode::UNAUTHORIZED);

    let ok = app
        .send(Method::GET, "/fynora-api/v1/ping", None, Some("secret"))
        .await;
    assert_eq!(ok.status, StatusCode::OK);
    assert_eq!(ok.json()["message"], "pong");

    let ok_query = app
        .send(Method::GET, "/fynora-api/health?key=secret", None, None)
        .await;
    assert_eq!(ok_query.status, StatusCode::OK);
}
