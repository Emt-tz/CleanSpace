use crate::model::{DeleteError, DeleteResult};
use crate::scanner::dir_size;
use crate::util::{expand, home};
use std::path::{Path, PathBuf};
use std::process::Command;

/// Directories where an app's leftover support files typically live.
fn leftover_roots() -> Vec<PathBuf> {
    let h = home();
    vec![
        h.join("Library/Caches"),
        h.join("Library/Application Support"),
        h.join("Library/Preferences"),
        h.join("Library/Logs"),
        h.join("Library/Saved Application State"),
        h.join("Library/Containers"),
        h.join("Library/Group Containers"),
        h.join("Library/HTTPStorages"),
        h.join("Library/WebKit"),
        h.join("Library/Application Scripts"),
    ]
}

/// The app's bundle identifier via `defaults read` (handles binary plists).
fn bundle_id(app: &Path) -> Option<String> {
    let info = app.join("Contents/Info");
    let out = Command::new("defaults")
        .arg("read")
        .arg(&info)
        .arg("CFBundleIdentifier")
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let id = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if id.is_empty() {
        None
    } else {
        Some(id)
    }
}

/// True if `app_path` is a legitimate uninstall target: a `.app` bundle sitting
/// directly in `/Applications` or `~/Applications`.
fn is_valid_app(app_path: &Path) -> bool {
    if app_path.extension().and_then(|e| e.to_str()) != Some("app") {
        return false;
    }
    let parent = match app_path.parent() {
        Some(p) => p,
        None => return false,
    };
    parent == Path::new("/Applications") || parent == expand("~/Applications")
}

/// Move a path into the user's Trash, returning the size moved.
fn move_to_trash(path: &Path) -> std::io::Result<u64> {
    let size = dir_size(path);
    let trash = home().join(".Trash");
    std::fs::create_dir_all(&trash)?;
    let base = path.file_name().unwrap_or_default();
    let mut dest = trash.join(base);
    let mut n = 1;
    while dest.exists() {
        let name = format!("{}-{}", base.to_string_lossy(), n);
        dest = trash.join(name);
        n += 1;
    }
    std::fs::rename(path, &dest)?;
    Ok(size)
}

/// Find leftover support files/folders belonging to `bundle`/`name`.
fn find_leftovers(bundle: &Option<String>, app_name: &str) -> Vec<PathBuf> {
    let mut hits = Vec::new();
    for root in leftover_roots() {
        let entries = match std::fs::read_dir(&root) {
            Ok(e) => e,
            Err(_) => continue,
        };
        for entry in entries.flatten() {
            let fname = entry.file_name();
            let name = fname.to_string_lossy();
            let matches_bundle = bundle
                .as_ref()
                .map(|b| name.contains(b.as_str()))
                .unwrap_or(false);
            // Only match by app display name for Application Support (avoids
            // over-matching common words elsewhere).
            let matches_name = root.ends_with("Application Support") && name == app_name;
            if matches_bundle || matches_name {
                hits.push(entry.path());
            }
        }
    }
    hits
}

/// Uninstall a set of apps: trash each `.app`, then remove its leftovers.
pub fn uninstall(app_paths: &[String]) -> DeleteResult {
    let mut freed = 0u64;
    let mut deleted = Vec::new();
    let mut failed = Vec::new();

    for raw in app_paths {
        let app = Path::new(raw);
        if !is_valid_app(app) {
            failed.push(DeleteError {
                path: raw.clone(),
                error: "not an app in /Applications or ~/Applications".into(),
            });
            continue;
        }

        let name = app
            .file_stem()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_default();
        let bundle = bundle_id(app);

        // Collect leftovers before removing the bundle.
        let leftovers = find_leftovers(&bundle, &name);

        // Trash the app bundle.
        match move_to_trash(app) {
            Ok(size) => {
                freed += size;
                deleted.push(raw.clone());
            }
            Err(e) => {
                failed.push(DeleteError {
                    path: raw.clone(),
                    error: format!("could not move app to Trash: {e}"),
                });
            }
        }

        // Remove leftovers (all inside allow-listed Library roots).
        for lo in leftovers {
            let size = dir_size(&lo);
            let res = if lo.is_dir() {
                std::fs::remove_dir_all(&lo)
            } else {
                std::fs::remove_file(&lo)
            };
            match res {
                Ok(_) => {
                    freed += size;
                    deleted.push(lo.to_string_lossy().to_string());
                }
                Err(e) => failed.push(DeleteError {
                    path: lo.to_string_lossy().to_string(),
                    error: e.to_string(),
                }),
            }
        }
    }

    DeleteResult { freed, deleted, failed }
}
