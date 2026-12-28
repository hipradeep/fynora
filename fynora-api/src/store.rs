use std::fmt;
use std::path::{Path, PathBuf};

use tokio::sync::RwLock;

use crate::content::{ContentItem, ContentType};

const CONTENT_FILE: &str = "content.json";
const IMAGES_DIR: &str = "images";
const MAX_ITEMS: usize = 200;

#[derive(Debug)]
pub enum StoreError {
    Io(std::io::Error),
    Json(serde_json::Error),
}

impl fmt::Display for StoreError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Io(error) => write!(formatter, "storage I/O failed: {error}"),
            Self::Json(error) => write!(formatter, "storage JSON failed: {error}"),
        }
    }
}

impl std::error::Error for StoreError {}

pub struct ContentStore {
    data_dir: PathBuf,
    items: RwLock<Vec<ContentItem>>,
}

impl ContentStore {
    pub async fn load(data_dir: PathBuf) -> Result<Self, StoreError> {
        tokio::fs::create_dir_all(data_dir.join(IMAGES_DIR))
            .await
            .map_err(StoreError::Io)?;

        let path = data_dir.join(CONTENT_FILE);
        let items = match tokio::fs::read(&path).await {
            Ok(bytes) => serde_json::from_slice(&bytes).map_err(StoreError::Json)?,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Vec::new(),
            Err(error) => return Err(StoreError::Io(error)),
        };

        Ok(Self {
            data_dir,
            items: RwLock::new(items),
        })
    }

    pub fn image_path(&self, id: &str) -> PathBuf {
        self.data_dir.join(IMAGES_DIR).join(format!("{id}.png"))
    }

    pub async fn list(&self, filter: Option<ContentType>) -> Vec<ContentItem> {
        let items = self.items.read().await;
        items
            .iter()
            .filter(|item| filter.is_none_or(|kind| item.content_type == kind))
            .cloned()
            .collect()
    }

    pub async fn get(&self, id: &str) -> Option<ContentItem> {
        self.items
            .read()
            .await
            .iter()
            .find(|item| item.id == id)
            .cloned()
    }

    pub async fn save_image(&self, id: &str, bytes: &[u8]) -> Result<(), StoreError> {
        tokio::fs::write(self.image_path(id), bytes)
            .await
            .map_err(StoreError::Io)
    }

    pub async fn remove_image(&self, id: &str) {
        let _ = tokio::fs::remove_file(self.image_path(id)).await;
    }

    pub async fn insert(&self, item: ContentItem) -> Result<(), StoreError> {
        let removed = {
            let mut items = self.items.write().await;
            let mut next = Vec::with_capacity(items.len() + 1);
            next.push(item);
            next.extend(items.iter().cloned());

            let mut removed = Vec::new();
            while next.len() > MAX_ITEMS {
                if let Some(old) = next.pop() {
                    removed.push(old.id);
                }
            }

            self.persist(&next).await?;
            *items = next;
            removed
        };

        for id in removed {
            self.remove_image(&id).await;
        }

        Ok(())
    }

    pub async fn delete(&self, id: &str) -> Result<bool, StoreError> {
        let removed = {
            let mut items = self.items.write().await;
            let Some(position) = items.iter().position(|item| item.id == id) else {
                return Ok(false);
            };

            let mut next = items.clone();
            let removed = next.remove(position);
            self.persist(&next).await?;
            *items = next;
            removed
        };

        if removed.content_type == ContentType::Image {
            self.remove_image(&removed.id).await;
        }

        Ok(true)
    }

    async fn persist(&self, items: &[ContentItem]) -> Result<(), StoreError> {
        let bytes = serde_json::to_vec_pretty(items).map_err(StoreError::Json)?;
        let path = self.data_dir.join(CONTENT_FILE);
        let temp = self.data_dir.join("content.json.tmp");

        tokio::fs::write(&temp, &bytes)
            .await
            .map_err(StoreError::Io)?;

        if let Err(error) = tokio::fs::rename(&temp, &path).await {
            if Path::new(&path).exists() {
                let _ = tokio::fs::remove_file(&path).await;
                tokio::fs::rename(&temp, &path)
                    .await
                    .map_err(StoreError::Io)?;
            } else {
                return Err(StoreError::Io(error));
            }
        }

        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use chrono::Utc;
    use uuid::Uuid;

    use super::*;

    fn temp_dir() -> PathBuf {
        std::env::temp_dir().join(format!("fynora-store-{}", Uuid::new_v4()))
    }

    fn item(content_type: ContentType, text: Option<&str>) -> ContentItem {
        ContentItem {
            id: Uuid::new_v4().to_string(),
            content_type,
            text: text.map(str::to_string),
            image_url: None,
            prompt: "prompt".to_string(),
            model: "test-model".to_string(),
            created_at: Utc::now(),
        }
    }

    #[tokio::test]
    async fn insert_persists_and_reloads() {
        let dir = temp_dir();
        let store = ContentStore::load(dir.clone()).await.expect("load");
        let text = item(ContentType::Text, Some("hello"));
        let id = text.id.clone();
        store.insert(text).await.expect("insert");
        drop(store);

        let reloaded = ContentStore::load(dir.clone()).await.expect("reload");
        let items = reloaded.list(None).await;

        assert_eq!(items.len(), 1);
        assert_eq!(items[0].id, id);
        assert_eq!(items[0].text.as_deref(), Some("hello"));

        let _ = tokio::fs::remove_dir_all(&dir).await;
    }

    #[tokio::test]
    async fn filters_by_type() {
        let dir = temp_dir();
        let store = ContentStore::load(dir.clone()).await.expect("load");
        store
            .insert(item(ContentType::Text, Some("text")))
            .await
            .expect("insert");
        store
            .insert(item(ContentType::Image, None))
            .await
            .expect("insert");

        assert_eq!(store.list(Some(ContentType::Text)).await.len(), 1);
        assert_eq!(store.list(Some(ContentType::Image)).await.len(), 1);
        assert_eq!(store.list(None).await.len(), 2);

        let _ = tokio::fs::remove_dir_all(&dir).await;
    }

    #[tokio::test]
    async fn delete_removes_item_and_image() {
        let dir = temp_dir();
        let store = ContentStore::load(dir.clone()).await.expect("load");
        let image = item(ContentType::Image, None);
        let id = image.id.clone();
        store
            .save_image(&id, b"image-bytes")
            .await
            .expect("save image");
        store.insert(image).await.expect("insert");

        assert!(store.delete(&id).await.expect("delete"));
        assert!(store.get(&id).await.is_none());
        assert!(!store.image_path(&id).exists());
        assert!(!store.delete(&id).await.expect("delete missing"));

        let _ = tokio::fs::remove_dir_all(&dir).await;
    }
}
