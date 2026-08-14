use crate::model::ScanItem;
use jwalk::WalkDir;
use std::collections::HashMap;
use std::ffi::OsString;
use std::os::unix::fs::MetadataExt;
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

/// Actual on-disk bytes for an entry: number of allocated 512-byte blocks × 512.
///
/// This is what `du` and Finder report, and — unlike `len()` (the apparent
/// file size) — it accounts for sparse files, HFS/APFS compression and holes.
/// Summing on-disk bytes keeps the storage map from wildly overcounting (a
/// compressed or sparse tree can report an apparent size many times its real
/// footprint), so totals stay ≤ the volume's used space.
#[inline]
fn disk_len(m: &std::fs::Metadata) -> u64 {
    m.blocks().saturating_mul(512)
}

/// Virtual / firmlinked mounts to skip when exploring from `/` so sizes aren't
/// double-counted or sent into a loop.
const CROSS_SKIP: &[&str] = &[
    "/System/Volumes",
    "/Volumes",
    "/dev",
    "/net",
    "/home",
    "/.vol",
    "/private/var/vm",
];

/// Directory basenames that are pure noise / handled elsewhere and should never
/// be descended into during broad home walks. Pruning these is the single
/// biggest scan speedup — `node_modules` and `.git` trees dwarf everything else.
const PRUNE_DIRS: &[&str] = &[
    "node_modules",
    ".git",
    "DerivedData",
    ".Trash",
    "Caches",
    // ~/Library isn't dot-prefixed, so `skip_hidden` doesn't catch it — without
    // this it dwarfs every other tree in a large-files walk. Its own app data
    // (Xcode, Mail, caches, containers) is already covered by other categories
    // and isn't "your personal data" anyway.
    "Library",
    // Downloads has its own category; walking it here would list the same
    // >200 MB files twice and double-count them in the reclaimable total.
    "Downloads",
];

/// Extra directories to skip when hunting for `node_modules`. `~/Library` in
/// particular is enormous and never holds project dependencies — descending
/// into it was the single worst scan-time offender.
const DEV_PRUNE: &[&str] = &[
    "node_modules",
    ".git",
    "DerivedData",
    ".Trash",
    "Caches",
    "Library",
    "Pictures",
    "Music",
    "Movies",
    "Applications",
    ".Trashes",
    ".npm",
    ".cache",
    // Common build-output dirs that never contain project dependencies.
    "build",
    "Pods",
    ".dart_tool",
    "target",
    ".next",
    ".gradle",
    "dist",
];

/// Total size (bytes) of all regular files under `path`.
///
/// The size accumulation happens *inside* jwalk's `process_read_dir` closure,
/// which runs in parallel across directories on jwalk's thread pool. Each
/// directory sums its own files' sizes and folds the result into a shared
/// atomic — so `stat` work is fully parallelized with bounded memory (entries
/// are streamed, never collected). Symlinks are not followed.
pub fn dir_size(path: &Path) -> u64 {
    let total = Arc::new(AtomicU64::new(0));
    let t = total.clone();
    let walker = WalkDir::new(path)
        .skip_hidden(false)
        .follow_links(false)
        .process_read_dir(move |_, _, _, children| {
            let mut sum = 0u64;
            for entry in children.iter().flatten() {
                if entry.file_type().is_file() {
                    sum += entry.metadata().map(|m| disk_len(&m)).unwrap_or(0);
                }
            }
            if sum > 0 {
                t.fetch_add(sum, Ordering::Relaxed);
            }
        });
    for _ in walker {}
    total.load(Ordering::Relaxed)
}

/// Recursive on-disk size that prunes virtual / firmlinked mounts (see
/// [`CROSS_SKIP`]). Measuring `/System` with plain [`dir_size`] would descend
/// into `/System/Volumes/Data` — the firmlink to the whole data volume — and
/// count every user file a second time. Returns `(size, denied_at_root)`.
pub fn dir_size_cross(path: &Path) -> (u64, bool) {
    if std::fs::read_dir(path).is_err() {
        return (0, true);
    }
    let total = Arc::new(AtomicU64::new(0));
    let t = total.clone();
    let walker = WalkDir::new(path)
        .skip_hidden(false)
        .follow_links(false)
        .process_read_dir(move |_, _, _, children| {
            children.retain(|entry| match entry {
                Ok(e) => !CROSS_SKIP.iter().any(|s| e.path() == Path::new(s)),
                Err(_) => true,
            });
            let mut sum = 0u64;
            for entry in children.iter().flatten() {
                if entry.file_type().is_file() {
                    sum += entry.metadata().map(|m| disk_len(&m)).unwrap_or(0);
                }
            }
            if sum > 0 {
                t.fetch_add(sum, Ordering::Relaxed);
            }
        });
    for _ in walker {}
    (total.load(Ordering::Relaxed), false)
}

/// Size of a single entry: recursive if a directory, `len()` if a file.
pub fn entry_size(path: &Path) -> u64 {
    match std::fs::symlink_metadata(path) {
        Ok(m) if m.is_dir() => dir_size(path),
        Ok(m) => disk_len(&m),
        Err(_) => 0,
    }
}

/// Like [`entry_size`], but also reports whether the entry was unreadable
/// (permission denied) so the UI can flag "No access".
pub fn entry_size_checked(path: &Path) -> (u64, bool) {
    match std::fs::symlink_metadata(path) {
        Ok(m) if m.is_dir() => {
            if std::fs::read_dir(path).is_err() {
                (0, true)
            } else {
                (dir_size(path), false)
            }
        }
        Ok(m) => (disk_len(&m), false),
        Err(_) => (0, true),
    }
}

/// Bucket every file under `root` onto its top-level child and sum sizes.
///
/// Like [`dir_size`], the `stat` work runs inside jwalk's parallel
/// `process_read_dir`: each directory computes the total size of its immediate
/// files, attributes it to the top-level child it descends from, and folds that
/// into a shared map under a brief lock. Memory stays bounded regardless of how
/// many files `root` contains.
fn breakdown_impl(root: &Path, cross_skip: bool, category: &str, safety: &str) -> Vec<ScanItem> {
    if !root.exists() {
        return Vec::new();
    }

    // Which immediate children are directories (one cheap readdir).
    let mut is_dir: HashMap<OsString, bool> = HashMap::new();
    if let Ok(entries) = std::fs::read_dir(root) {
        for e in entries.flatten() {
            let dir = e.file_type().map(|t| t.is_dir()).unwrap_or(false);
            is_dir.insert(e.file_name(), dir);
        }
    }

    let sizes: Arc<Mutex<HashMap<OsString, u64>>> = Arc::new(Mutex::new(HashMap::new()));
    let acc = sizes.clone();
    let root_owned = root.to_path_buf();

    let walker = WalkDir::new(root)
        .skip_hidden(false)
        .follow_links(false)
        .process_read_dir(move |_, path, _, children| {
            if cross_skip {
                children.retain(|entry| match entry {
                    Ok(e) => !CROSS_SKIP.iter().any(|s| e.path() == Path::new(s)),
                    Err(_) => true,
                });
            }

            // Build this directory's contribution locally, then merge once.
            let mut local: HashMap<OsString, u64> = HashMap::new();
            if path == root_owned {
                // Files sitting directly in root are each their own bucket.
                for entry in children.iter().flatten() {
                    if entry.file_type().is_file() {
                        let len = entry.metadata().map(|m| disk_len(&m)).unwrap_or(0);
                        if len > 0 {
                            *local.entry(entry.file_name().to_os_string()).or_insert(0) += len;
                        }
                    }
                }
            } else if let Ok(rel) = path.strip_prefix(&root_owned) {
                if let Some(first) = rel.components().next() {
                    let key = first.as_os_str().to_os_string();
                    let mut sum = 0u64;
                    for entry in children.iter().flatten() {
                        if entry.file_type().is_file() {
                            sum += entry.metadata().map(|m| disk_len(&m)).unwrap_or(0);
                        }
                    }
                    if sum > 0 {
                        *local.entry(key).or_insert(0) += sum;
                    }
                }
            }

            if !local.is_empty() {
                let mut g = acc.lock().unwrap();
                for (k, v) in local {
                    *g.entry(k).or_insert(0) += v;
                }
            }
        });
    for _ in walker {}

    let sizes = Arc::try_unwrap(sizes)
        .ok()
        .and_then(|m| m.into_inner().ok())
        .unwrap_or_default();

    let mut items: Vec<ScanItem> = sizes
        .into_iter()
        .filter(|(_, size)| *size > 0)
        .map(|(name, size)| {
            let dir = *is_dir.get(&name).unwrap_or(&true);
            ScanItem {
                path: root.join(&name).to_string_lossy().to_string(),
                name: name.to_string_lossy().to_string(),
                size,
                is_dir: dir,
                safety: safety.to_string(),
                category: category.to_string(),
                denied: false,
                reason: String::new(),
            }
        })
        .collect();
    items.sort_by(|a, b| b.size.cmp(&a.size));
    items
}

/// List the immediate children of `root`, each with its recursive size.
pub fn list_children(root: &Path, category: &str, safety: &str) -> Vec<ScanItem> {
    breakdown_impl(root, false, category, safety)
}

/// Immediate-children breakdown for the Storage Explorer. Works on ANY path
/// (including system locations) and prunes virtual/firmlinked mounts under `/`.
pub fn dir_breakdown(root: &Path) -> Vec<ScanItem> {
    breakdown_impl(root, true, "explorer", "caution")
}

/// List immediate children of `root` *cheaply* — one `readdir` plus one `stat`
/// per child. Files get their real size immediately; directories come back with
/// size 0 so the caller can compute (and stream) their sizes on demand. This is
/// what keeps the Storage Explorer instant even under `~/Library` or `/`.
pub fn list_dir(root: &Path) -> Vec<ScanItem> {
    let mut items = Vec::new();
    let entries = match std::fs::read_dir(root) {
        Ok(e) => e,
        Err(_) => return items,
    };
    for e in entries.flatten() {
        let path = e.path();
        if CROSS_SKIP.iter().any(|s| path == Path::new(s)) {
            continue;
        }
        let ft = match e.file_type() {
            Ok(t) => t,
            Err(_) => continue,
        };
        let is_dir = ft.is_dir();
        // `DirEntry::metadata` does not traverse symlinks, so a symlink is sized
        // as the link itself and never walked.
        let size = if is_dir {
            0
        } else {
            e.metadata().map(|m| disk_len(&m)).unwrap_or(0)
        };
        // Cheaply detect unreadable directories (needs Full Disk Access / admin)
        // so the UI can show "No access" instead of a misleading "0 bytes".
        let denied = is_dir && std::fs::read_dir(&path).is_err();
        items.push(ScanItem {
            path: path.to_string_lossy().to_string(),
            name: e.file_name().to_string_lossy().to_string(),
            size,
            is_dir,
            safety: "caution".to_string(),
            category: "explorer".to_string(),
            denied,
            reason: String::new(),
        });
    }
    items.sort_by(|a, b| {
        b.size
            .cmp(&a.size)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
    });
    items
}

/// Find directories named `target` (e.g. `node_modules`, `DerivedData`) under
/// `root`, bounded by `max_depth`. Prunes descent into a match (so nested
/// `node_modules` aren't counted twice) and skips other noise directories.
pub fn find_named_dirs(
    root: &Path,
    target: &str,
    max_depth: usize,
    category: &str,
    safety: &str,
) -> Vec<ScanItem> {
    let mut items = Vec::new();
    if !root.exists() {
        return items;
    }
    let target_owned = target.to_string();
    let walker = WalkDir::new(root)
        .skip_hidden(true)
        .follow_links(false)
        .max_depth(max_depth)
        .process_read_dir(move |_, path, _, children| {
            // Don't descend into a matched target directory.
            if path.file_name().map(|n| n.to_string_lossy() == *target_owned).unwrap_or(false) {
                children.clear();
                return;
            }
            children.retain(|entry| match entry {
                Ok(e) => {
                    if e.file_type().is_dir() {
                        let name = e.file_name();
                        let n = name.to_string_lossy();
                        n == *target_owned || !DEV_PRUNE.iter().any(|s| *s == n)
                    } else {
                        true
                    }
                }
                Err(_) => false,
            });
        });

    for entry in walker.into_iter().flatten() {
        if entry.file_type().is_dir() && entry.file_name().to_string_lossy() == target {
            let path = entry.path();
            let size = dir_size(&path);
            if size == 0 {
                continue;
            }
            items.push(ScanItem {
                path: path.to_string_lossy().to_string(),
                name: path
                    .parent()
                    .and_then(|p| p.file_name())
                    .map(|n| format!("{}/{}", n.to_string_lossy(), target))
                    .unwrap_or_else(|| target.to_string()),
                size,
                is_dir: true,
                safety: safety.to_string(),
                category: category.to_string(),
                denied: false,
                reason: String::new(),
            });
        }
    }
    items.sort_by(|a, b| b.size.cmp(&a.size));
    items.truncate(300);
    items
}

/// Find individual files larger than `min_bytes` under `root`, bounded depth,
/// pruning heavy noise directories for speed.
pub fn find_large_files(
    root: &Path,
    min_bytes: u64,
    max_depth: usize,
    category: &str,
    safety: &str,
) -> Vec<ScanItem> {
    let mut items = Vec::new();
    if !root.exists() {
        return items;
    }
    let walker = WalkDir::new(root)
        .skip_hidden(true)
        .follow_links(false)
        .max_depth(max_depth)
        .process_read_dir(|_, _, _, children| {
            children.retain(|entry| match entry {
                Ok(e) => {
                    if e.file_type().is_dir() {
                        let name = e.file_name();
                        !PRUNE_DIRS.iter().any(|s| *s == name.to_string_lossy())
                    } else {
                        true
                    }
                }
                Err(_) => true,
            });
        });
    for entry in walker.into_iter().flatten() {
        if entry.file_type().is_file() {
            if let Ok(meta) = entry.metadata() {
                if meta.len() >= min_bytes {
                    let path = entry.path();
                    items.push(ScanItem {
                        path: path.to_string_lossy().to_string(),
                        name: entry.file_name().to_string_lossy().to_string(),
                        size: meta.len(),
                        is_dir: false,
                        safety: safety.to_string(),
                        category: category.to_string(),
                        denied: false,
                        reason: String::new(),
                    });
                }
            }
        }
    }
    items.sort_by(|a, b| b.size.cmp(&a.size));
    items.truncate(200);
    items
}
