use std::process::ExitCode;

use fynora_api::config::Config;
use fynora_api::state::AppState;
use fynora_api::{app, shutdown};
use tokio::net::TcpListener;
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> ExitCode {
    init_tracing();

    let config = match Config::from_env() {
        Ok(config) => config,
        Err(error) => {
            eprintln!("invalid configuration: {error}");
            return ExitCode::FAILURE;
        }
    };

    match serve(config).await {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("server error: {error}");
            ExitCode::FAILURE
        }
    }
}

fn init_tracing() {
    let filter = EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info"));
    tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_ansi(false)
        .with_target(false)
        .compact()
        .init();
}

async fn serve(config: Config) -> Result<(), Box<dyn std::error::Error>> {
    let state = AppState::new(&config).await?;
    let address = config.bind_addr();
    let listener = TcpListener::bind(&address).await?;

    tracing::info!(
        address = %address,
        version = env!("CARGO_PKG_VERSION"),
        data_dir = %config.data_dir.display(),
        openai_configured = config.openai.api_key.is_some(),
        auth_enabled = config.api_token.is_some(),
        "fynora-api listening"
    );

    axum::serve(listener, app::router(state))
        .with_graceful_shutdown(shutdown::shutdown_signal())
        .await?;

    Ok(())
}
