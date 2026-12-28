use std::fmt;
use std::sync::Arc;

use crate::config::Config;
use crate::openai::{OpenAiClient, OpenAiError};
use crate::store::{ContentStore, StoreError};

#[derive(Clone)]
pub struct AppState {
    pub store: Arc<ContentStore>,
    pub openai: Arc<OpenAiClient>,
    pub api_token: Option<Arc<str>>,
}

#[derive(Debug)]
pub enum InitError {
    Store(StoreError),
    OpenAi(OpenAiError),
}

impl fmt::Display for InitError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Store(error) => write!(formatter, "could not load content store: {error}"),
            Self::OpenAi(error) => write!(formatter, "could not create OpenAI client: {error}"),
        }
    }
}

impl std::error::Error for InitError {}

impl AppState {
    pub async fn new(config: &Config) -> Result<Self, InitError> {
        let store = ContentStore::load(config.data_dir.clone())
            .await
            .map_err(InitError::Store)?;
        let openai = OpenAiClient::new(&config.openai).map_err(InitError::OpenAi)?;

        Ok(Self {
            store: Arc::new(store),
            openai: Arc::new(openai),
            api_token: config.api_token.as_deref().map(Arc::from),
        })
    }
}
