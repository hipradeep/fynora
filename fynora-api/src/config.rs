use std::env;
use std::fmt;
use std::path::PathBuf;

pub const DEFAULT_HOST: &str = "0.0.0.0";
pub const DEFAULT_PORT: u16 = 8080;
pub const DEFAULT_DATA_DIR: &str = "./data";
pub const DEFAULT_OPENAI_BASE_URL: &str = "https://api.openai.com/v1";
pub const DEFAULT_TEXT_MODEL: &str = "gpt-4o-mini";
pub const DEFAULT_IMAGE_MODEL: &str = "gpt-image-1";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Config {
    pub host: String,
    pub port: u16,
    pub data_dir: PathBuf,
    pub api_token: Option<String>,
    pub openai: OpenAiConfig,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpenAiConfig {
    pub api_key: Option<String>,
    pub base_url: String,
    pub text_model: String,
    pub image_model: String,
}

#[derive(Debug, PartialEq, Eq)]
pub enum ConfigError {
    InvalidPort(String),
}

impl fmt::Display for ConfigError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidPort(value) => {
                write!(
                    formatter,
                    "PORT must be a number between 0 and 65535, got {value:?}"
                )
            }
        }
    }
}

impl std::error::Error for ConfigError {}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Self::from_lookup(|key| env::var(key).ok())
    }

    pub fn from_lookup<F>(lookup: F) -> Result<Self, ConfigError>
    where
        F: Fn(&str) -> Option<String>,
    {
        let value = |key: &str| {
            lookup(key)
                .map(|raw| raw.trim().to_string())
                .filter(|raw| !raw.is_empty())
        };

        let host = value("HOST").unwrap_or_else(|| DEFAULT_HOST.to_string());

        let port = match value("PORT") {
            Some(raw) => raw
                .parse::<u16>()
                .map_err(|_| ConfigError::InvalidPort(raw))?,
            None => DEFAULT_PORT,
        };

        let data_dir =
            PathBuf::from(value("DATA_DIR").unwrap_or_else(|| DEFAULT_DATA_DIR.to_string()));

        let base_url = value("OPENAI_BASE_URL")
            .map(|raw| raw.trim_end_matches('/').to_string())
            .filter(|raw| !raw.is_empty())
            .unwrap_or_else(|| DEFAULT_OPENAI_BASE_URL.to_string());

        let openai = OpenAiConfig {
            api_key: value("OPENAI_API_KEY"),
            base_url,
            text_model: value("OPENAI_TEXT_MODEL")
                .unwrap_or_else(|| DEFAULT_TEXT_MODEL.to_string()),
            image_model: value("OPENAI_IMAGE_MODEL")
                .unwrap_or_else(|| DEFAULT_IMAGE_MODEL.to_string()),
        };

        Ok(Self {
            host,
            port,
            data_dir,
            api_token: value("API_TOKEN"),
            openai,
        })
    }

    pub fn bind_addr(&self) -> String {
        format!("{}:{}", self.host, self.port)
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;

    use super::*;

    fn config_from(pairs: &[(&str, &str)]) -> Result<Config, ConfigError> {
        let values: HashMap<&str, &str> = pairs.iter().copied().collect();
        Config::from_lookup(|key| values.get(key).map(|value| (*value).to_string()))
    }

    #[test]
    fn uses_defaults_when_unset() {
        let config = config_from(&[]).expect("defaults are valid");
        assert_eq!(config.host, "0.0.0.0");
        assert_eq!(config.port, 8080);
        assert_eq!(config.bind_addr(), "0.0.0.0:8080");
        assert_eq!(config.data_dir, PathBuf::from("./data"));
        assert_eq!(config.api_token, None);
        assert_eq!(config.openai.api_key, None);
        assert_eq!(config.openai.base_url, DEFAULT_OPENAI_BASE_URL);
        assert_eq!(config.openai.text_model, DEFAULT_TEXT_MODEL);
        assert_eq!(config.openai.image_model, DEFAULT_IMAGE_MODEL);
    }

    #[test]
    fn reads_host_and_port() {
        let config = config_from(&[("HOST", "127.0.0.1"), ("PORT", "9090")]).expect("valid config");
        assert_eq!(config.host, "127.0.0.1");
        assert_eq!(config.port, 9090);
        assert_eq!(config.bind_addr(), "127.0.0.1:9090");
    }

    #[test]
    fn reads_content_and_openai_settings() {
        let config = config_from(&[
            ("DATA_DIR", "/var/lib/fynora-api"),
            ("API_TOKEN", "secret"),
            ("OPENAI_API_KEY", "sk-test"),
            ("OPENAI_BASE_URL", "https://proxy.test/v1/"),
            ("OPENAI_TEXT_MODEL", "gpt-test-mini"),
            ("OPENAI_IMAGE_MODEL", "gpt-image-test"),
        ])
        .expect("valid config");

        assert_eq!(config.data_dir, PathBuf::from("/var/lib/fynora-api"));
        assert_eq!(config.api_token.as_deref(), Some("secret"));
        assert_eq!(config.openai.api_key.as_deref(), Some("sk-test"));
        assert_eq!(config.openai.base_url, "https://proxy.test/v1");
        assert_eq!(config.openai.text_model, "gpt-test-mini");
        assert_eq!(config.openai.image_model, "gpt-image-test");
    }

    #[test]
    fn ignores_blank_values() {
        let config = config_from(&[
            ("HOST", "  "),
            ("PORT", ""),
            ("DATA_DIR", " "),
            ("API_TOKEN", ""),
            ("OPENAI_API_KEY", " "),
            ("OPENAI_BASE_URL", "  "),
        ])
        .expect("defaults are valid");

        assert_eq!(config.host, "0.0.0.0");
        assert_eq!(config.port, 8080);
        assert_eq!(config.data_dir, PathBuf::from("./data"));
        assert_eq!(config.api_token, None);
        assert_eq!(config.openai.api_key, None);
        assert_eq!(config.openai.base_url, DEFAULT_OPENAI_BASE_URL);
    }

    #[test]
    fn rejects_invalid_port() {
        let error = config_from(&[("PORT", "abc")]).expect_err("port must fail");
        assert_eq!(error, ConfigError::InvalidPort("abc".to_string()));
    }
}
