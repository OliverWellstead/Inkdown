//! C ABI for the Inkdown vault backend.
//!
//! The Swift app sends one JSON object per call:
//! `{"op": "load_all", "vault": "/path/to/Notes", ...}`.
//! Every reply is `{"ok": true, "data": ...}` or `{"ok": false, "error": "..."}`.

mod vault;

use serde_json::{json, Value};
use std::collections::BTreeSet;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::Mutex;
use uuid::Uuid;
use vault::{BackendError, Vault};

/// Serialises every vault operation. Autosaves can run off the main thread
/// while the UI reads the library, and one writer prevents interleaved
/// temporary files or delete/restore races.
static VAULT_LOCK: Mutex<()> = Mutex::new(());

fn lock_vault() -> std::sync::MutexGuard<'static, ()> {
    VAULT_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn error_response(message: &str) -> String {
    json!({ "ok": false, "error": message }).to_string()
}

fn into_c_string(value: String) -> *mut c_char {
    match CString::new(value) {
        Ok(value) => value.into_raw(),
        Err(_) => CString::new(error_response("The response contained an invalid character."))
            .expect("a constant JSON response has no NUL byte")
            .into_raw(),
    }
}

fn respond(result: Result<Value, BackendError>) -> *mut c_char {
    match result {
        Ok(data) => into_c_string(json!({ "ok": true, "data": data }).to_string()),
        Err(error) => into_c_string(error_response(&error.0)),
    }
}

fn request_string<'a>(request: &'a Value, key: &str) -> Result<&'a str, BackendError> {
    request
        .get(key)
        .and_then(Value::as_str)
        .ok_or_else(|| BackendError(format!("The request is missing “{key}”.")))
}

fn optional_string<'a>(request: &'a Value, key: &str) -> Option<&'a str> {
    request.get(key).and_then(Value::as_str)
}

fn dispatch(text: &str) -> Result<Value, BackendError> {
    let request: Value = serde_json::from_str(text)?;
    let operation = request_string(&request, "op")?;
    let vault = Vault::new(request_string(&request, "vault")?);
    let _guard = lock_vault();

    match operation {
        "prepare" => vault
            .prepare()
            .map(|identifier| json!({ "vaultIdentifier": identifier })),
        "load_all" => vault.load_all(),
        "save" => {
            let document = request_string(&request, "document")?;
            let folder = optional_string(&request, "folder").unwrap_or("");
            let existing = optional_string(&request, "existingURL").map(PathBuf::from);
            let rename_file = request
                .get("renameFile")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            vault.save(document, existing.as_deref(), folder, rename_file)
        }
        "delete" => {
            let url = PathBuf::from(request_string(&request, "url")?);
            vault.delete(&url)
        }
        "delete_permanently" => {
            let url = PathBuf::from(request_string(&request, "url")?);
            vault.delete_permanently(&url)
        }
        "delete_backups" => {
            let id = Uuid::parse_str(request_string(&request, "documentID")?)
                .map_err(|_| BackendError("The document identifier is not valid.".into()))?;
            vault.delete_backups_for_id(id)
        }
        "trashed_documents" => Ok(vault.trashed_documents()),
        "backed_up_documents" => Ok(vault.backed_up_documents()),
        "restore_trash" => {
            if let Some(url) = optional_string(&request, "url") {
                vault.restore_trash(&PathBuf::from(url))
            } else {
                vault.restore_all_trash()
            }
        }
        "empty_trash" => vault.empty_trash(),
        "backup_files" => {
            let title = request_string(&request, "title")?;
            let current = optional_string(&request, "currentURL").map(PathBuf::from);
            Ok(vault.backup_files(title, current.as_deref()))
        }
        "save_template" => {
            let document = request_string(&request, "document")?;
            let name = request_string(&request, "name")?;
            vault.save_template(document, name)
        }
        "templates" => Ok(vault.templates()),
        "image_files" => vault.image_files(),
        "remove_unreferenced_images" => {
            let referenced = request
                .get("referenced")
                .and_then(Value::as_array)
                .map(|values| {
                    values
                        .iter()
                        .filter_map(Value::as_str)
                        .map(|value| value.to_string())
                        .collect::<BTreeSet<_>>()
                })
                .unwrap_or_default();
            vault.remove_unreferenced_images(&referenced)
        }
        "list_folders" => vault.list_folders(),
        "create_folder" => {
            let name = request_string(&request, "name")?;
            let parent = optional_string(&request, "parent").unwrap_or("");
            vault.create_folder(name, parent)
        }
        "move_folder" => {
            let path = request_string(&request, "path")?;
            let parent = optional_string(&request, "parent").unwrap_or("");
            vault.move_folder(path, parent)
        }
        "rename_folder" => {
            let path = request_string(&request, "path")?;
            let name = request_string(&request, "name")?;
            vault.rename_folder(path, name)
        }
        "remove_empty_folder" => {
            let path = request_string(&request, "path")?;
            vault.remove_empty_folder(path)
        }
        other => Err(BackendError(format!("Unknown backend operation “{other}”."))),
    }
}

#[no_mangle]
pub extern "C" fn inkdown_backend_call(request: *const c_char) -> *mut c_char {
    if request.is_null() {
        return into_c_string(error_response("The backend request was empty."));
    }
    let request = match unsafe { CStr::from_ptr(request) }.to_str() {
        Ok(request) => request.to_owned(),
        Err(_) => {
            return into_c_string(error_response(
                "The backend request was not valid UTF-8.",
            ))
        }
    };
    match catch_unwind(AssertUnwindSafe(|| dispatch(&request))) {
        Ok(result) => respond(result),
        Err(_) => into_c_string(error_response(
            "The Rust vault backend stopped unexpectedly.",
        )),
    }
}

#[no_mangle]
pub extern "C" fn inkdown_backend_store_image(
    vault: *const c_char,
    file_extension: *const c_char,
    timestamp: f64,
    bytes: *const u8,
    length: usize,
) -> *mut c_char {
    if vault.is_null() {
        return into_c_string(error_response("The notes folder was missing."));
    }
    if bytes.is_null() && length > 0 {
        return into_c_string(error_response("The image data was missing."));
    }

    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Value, BackendError> {
        let vault_path = unsafe { CStr::from_ptr(vault) }
            .to_str()
            .map_err(|_| BackendError("The notes folder path was not valid UTF-8.".into()))?;
        let extension = if file_extension.is_null() {
            "png".to_string()
        } else {
            unsafe { CStr::from_ptr(file_extension) }
                .to_str()
                .map_err(|_| BackendError("The image extension was not valid UTF-8.".into()))?
                .to_string()
        };
        let data = if length == 0 {
            &[][..]
        } else {
            unsafe { std::slice::from_raw_parts(bytes, length) }
        };
        let vault = Vault::new(vault_path);
        let _guard = lock_vault();
        vault
            .store_image(data, &extension, timestamp)
            .map(|value| value)
    }));

    match result {
        Ok(result) => respond(result),
        Err(_) => into_c_string(error_response(
            "The Rust vault backend stopped unexpectedly.",
        )),
    }
}

#[no_mangle]
pub extern "C" fn inkdown_backend_free(value: *mut c_char) {
    if value.is_null() {
        return;
    }
    unsafe {
        drop(CString::from_raw(value));
    }
}
