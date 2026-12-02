//! Portable core for Inkdown: document model, Markdown, mathematics, storage.

pub mod chart;
pub mod diff;
pub mod export;
pub mod graph;
pub mod markdown;
pub mod math;
pub mod mermaid;
pub mod models;
pub mod note_graph;
pub mod pdf;
pub mod repository;
pub mod search;
pub mod versions;

pub use markdown::{
    extract_tags, inline_plain_text, parse, parse_inline, plain_text, title_candidate, toggle_task,
    Block, Inline,
};
pub use models::*;
pub use diff::{DiffKind, DiffLine, MAXIMUM_LINES as DIFF_MAXIMUM_LINES};
pub use pdf::{document_with_images as pdf_with_images, PdfImage, PdfImages};
pub use repository::{LoadReport, NotesRepository, RepoError, StoredDocument};
pub use versions::{VersionSnapshot, VersionStore};
