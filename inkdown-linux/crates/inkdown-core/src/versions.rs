//! Version history stored under `.versions/<document-id>/`.
//!
//! Snapshots are ordinary `.inkdown` files so a version can be opened,
//! copied or recovered without this app. Labels are sidecar files, and named
//! versions are never pruned.

use crate::models::CanvasDocument;
use chrono::{DateTime, SecondsFormat, Utc};
use std::fs;
use std::path::{Path, PathBuf};
use uuid::Uuid;

use crate::repository::{RepoError, Result};

#[derive(Clone, Debug)]
pub struct VersionSnapshot {
    pub url: PathBuf,
    pub created_at: DateTime<Utc>,
    pub label: Option<String>,
    pub document: CanvasDocument,
}

#[derive(Clone, Debug)]
pub struct VersionStore {
    pub root: PathBuf,
}

impl VersionStore {
    pub fn new(root: impl Into<PathBuf>) -> Self {
        Self { root: root.into() }
    }

    fn folder_for(&self, document_id: Uuid) -> PathBuf {
        self.root.join(document_id.to_string())
    }

    pub fn capture(
        &self,
        document: &CanvasDocument,
        label: Option<&str>,
    ) -> Result<Option<VersionSnapshot>> {
        let folder = self.folder_for(document.id);
        fs::create_dir_all(&folder)?;
        let data = serde_json::to_vec_pretty(document)?;
        let hash = short_hash(&data);

        let existing = self.snapshots(document.id);
        if let Some(latest) = existing.first() {
            if label.is_none() && latest.label.is_none() {
                let latest_data = fs::read(&latest.url).unwrap_or_default();
                if short_hash(&latest_data) == hash {
                    return Ok(None);
                }
            }
        }

        let now = Utc::now();
        let stem = format!("{}-{hash}", now.format("%Y%m%d-%H%M%S-%3f"));
        let mut url = folder.join(format!("{stem}.inkdown"));
        let mut counter = 2;
        while url.exists() {
            url = folder.join(format!("{stem}-{counter}.inkdown"));
            counter += 1;
        }
        fs::write(&url, data)?;
        if let Some(label) = label.map(str::trim).filter(|label| !label.is_empty()) {
            fs::write(url.with_extension("label"), label)?;
        }
        let snapshot = VersionSnapshot {
            url,
            created_at: now,
            label: label.map(|s| s.trim().to_string()).filter(|s| !s.is_empty()),
            document: document.clone(),
        };
        self.prune(document.id);
        Ok(Some(snapshot))
    }

    pub fn snapshots(&self, document_id: Uuid) -> Vec<VersionSnapshot> {
        let folder = self.folder_for(document_id);
        let Ok(entries) = fs::read_dir(&folder) else { return Vec::new() };
        let mut snapshots = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) != Some("inkdown") {
                continue;
            }
            let Ok(data) = fs::read(&path) else { continue };
            let Ok(document) = serde_json::from_slice::<CanvasDocument>(&data) else { continue };
            let label = fs::read_to_string(path.with_extension("label"))
                .ok()
                .map(|text| text.trim().to_string())
                .filter(|text| !text.is_empty());
            let created_at = fs::metadata(&path)
                .and_then(|meta| meta.modified())
                .map(DateTime::<Utc>::from)
                .unwrap_or_else(|_| Utc::now());
            snapshots.push(VersionSnapshot { url: path, created_at, label, document });
        }
        snapshots.sort_by(|a, b| b.url.file_name().cmp(&a.url.file_name()));
        snapshots
    }

    pub fn load(&self, snapshot: &VersionSnapshot) -> Result<CanvasDocument> {
        let data = fs::read(&snapshot.url)?;
        serde_json::from_slice(&data).map_err(RepoError::from)
    }

    pub fn delete(&self, snapshot: &VersionSnapshot) -> Result<()> {
        fs::remove_file(&snapshot.url)?;
        let _ = fs::remove_file(snapshot.url.with_extension("label"));
        Ok(())
    }

    /// Keeps every named version and the newest 40 unnamed ones.
    pub fn prune(&self, document_id: Uuid) {
        let snapshots = self.snapshots(document_id);
        let mut unnamed = 0;
        for snapshot in snapshots.into_iter().filter(|s| s.label.is_none()) {
            unnamed += 1;
            if unnamed > 40 {
                let _ = fs::remove_file(&snapshot.url);
            }
        }
    }

    pub fn latest(&self, document_id: Uuid) -> Option<VersionSnapshot> {
        self.snapshots(document_id).into_iter().next()
    }

    /// Removes every snapshot for a permanently deleted note.
    pub fn delete_all(&self, document_id: Uuid) {
        let folder = self.folder_for(document_id);
        let _ = fs::remove_dir_all(folder);
    }

    pub fn snapshot_summary(snapshot: &VersionSnapshot) -> String {
        let stamp = snapshot
            .created_at
            .to_rfc3339_opts(SecondsFormat::Secs, true);
        match &snapshot.label {
            Some(label) => format!("{label} — {stamp}"),
            None => stamp,
        }
    }

    pub fn export_restore(document: &CanvasDocument) -> (CanvasDocument, DateTime<Utc>) {
        (document.clone(), Utc::now())
    }

    pub fn snapshot_path(&self, document_id: Uuid, sequence: usize) -> Option<PathBuf> {
        self.snapshots(document_id).get(sequence).map(|snapshot| snapshot.url.clone())
    }

    pub fn is_version_file(path: &Path) -> bool {
        path.extension().and_then(|s| s.to_str()) == Some("inkdown")
    }
}

fn short_hash(data: &[u8]) -> String {
    // FNV-1a: stable across runs and sufficient for content deduplication.
    let mut hash: u64 = 0xcbf29ce484222325;
    for byte in data {
        hash ^= *byte as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    format!("{hash:016x}")[..12].to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn document() -> CanvasDocument {
        CanvasDocument {
            id: Uuid::parse_str("11111111-1111-1111-1111-111111111111").unwrap(),
            title: "Versioned".into(),
            ..Default::default()
        }
    }

    #[test]
    fn captures_deduplicates_and_labels() {
        let directory = tempfile::tempdir().unwrap();
        let store = VersionStore::new(directory.path());
        let document = document();
        assert!(store.capture(&document, None).unwrap().is_some());
        assert!(store.capture(&document, None).unwrap().is_none());

        let mut changed = document.clone();
        changed.title = "Versioned again".into();
        assert!(store.capture(&changed, Some("Milestone")).unwrap().is_some());
        let snapshots = store.snapshots(document.id);
        assert_eq!(snapshots.len(), 2);
        assert!(snapshots.iter().any(|s| s.label.as_deref() == Some("Milestone")));
    }

    #[test]
    fn restores_a_snapshot() {
        let directory = tempfile::tempdir().unwrap();
        let store = VersionStore::new(directory.path());
        let mut document = document();
        document.title = "First".into();
        let snapshot = store.capture(&document, None).unwrap().unwrap();
        document.title = "Second".into();
        store.capture(&document, None).unwrap();
        let restored = store.load(&snapshot).unwrap();
        assert_eq!(restored.title, "First");
    }

    #[test]
    fn deletion_removes_folder() {
        let directory = tempfile::tempdir().unwrap();
        let store = VersionStore::new(directory.path());
        let document = document();
        store.capture(&document, None).unwrap();
        store.delete_all(document.id);
        assert!(store.snapshots(document.id).is_empty());
    }
}
