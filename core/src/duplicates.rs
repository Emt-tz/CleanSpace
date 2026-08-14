use jwalk::WalkDir;
use serde::Serialize;
use std::collections::hash_map::DefaultHasher;
use std::collections::HashMap;
use std::hash::Hasher;
use std::io::Read;
use std::path::{Path, PathBuf};

#[derive(Serialize)]
pub struct DupGroup {
    /// Content signature shared by all files in the group.
    pub hash: String,
    /// Size of each (identical) file in bytes.
    pub size: u64,
    /// Reclaimable bytes if all but one copy are removed.
    pub wasted: u64,
    pub count: usize,
    pub files: Vec<String>,
}

/// Directory names we never descend into when hunting for duplicates — noise,
/// system caches, and reinstallable content that isn't "user data".
const SKIP_DIRS: &[&str] = &[
    "Library",
    "node_modules",
    ".git",
    "DerivedData",
    ".Trash",
    "Caches",
    ".cache",
    "Applications",
];

/// Hash a file's contents. For large files we sample the head and tail plus the
/// length, which is more than enough to distinguish non-duplicates while
/// keeping the scan fast.
fn hash_file(path: &Path, size: u64) -> Option<u64> {
    let mut file = std::fs::File::open(path).ok()?;
    let mut hasher = DefaultHasher::new();
    hasher.write_u64(size);

    const SAMPLE: usize = 4 * 1024 * 1024; // 4 MB
    if size <= (2 * SAMPLE) as u64 {
        let mut buf = Vec::new();
        file.read_to_end(&mut buf).ok()?;
        hasher.write(&buf);
    } else {
        use std::io::{Seek, SeekFrom};
        let mut head = vec![0u8; SAMPLE];
        file.read_exact(&mut head).ok()?;
        hasher.write(&head);
        let mut tail = vec![0u8; SAMPLE];
        file.seek(SeekFrom::End(-(SAMPLE as i64))).ok()?;
        file.read_exact(&mut tail).ok()?;
        hasher.write(&tail);
    }
    Some(hasher.finish())
}

/// Find groups of identical files at or above `min_size` under `root`.
pub fn find_duplicates(root: &Path, min_size: u64, max_depth: usize) -> Vec<DupGroup> {
    // Pass 1: bucket candidate files by size (cheap).
    let mut by_size: HashMap<u64, Vec<PathBuf>> = HashMap::new();

    let walker = WalkDir::new(root)
        .skip_hidden(true)
        .follow_links(false)
        .max_depth(max_depth)
        .process_read_dir(|_, _, _, children| {
            children.retain(|entry| match entry {
                Ok(e) => {
                    if e.file_type().is_dir() {
                        let name = e.file_name().to_string_lossy();
                        !SKIP_DIRS.iter().any(|s| *s == name)
                    } else {
                        true
                    }
                }
                Err(_) => false,
            });
        });

    for entry in walker.into_iter().flatten() {
        if entry.file_type().is_file() {
            if let Ok(meta) = entry.metadata() {
                if meta.len() >= min_size {
                    by_size.entry(meta.len()).or_default().push(entry.path());
                }
            }
        }
    }

    // Pass 2: within each size bucket that has collisions, hash to confirm.
    let mut groups = Vec::new();
    for (size, paths) in by_size {
        if paths.len() < 2 {
            continue;
        }
        let mut by_hash: HashMap<u64, Vec<PathBuf>> = HashMap::new();
        for p in paths {
            if let Some(h) = hash_file(&p, size) {
                by_hash.entry(h).or_default().push(p);
            }
        }
        for (h, files) in by_hash {
            if files.len() < 2 {
                continue;
            }
            let count = files.len();
            groups.push(DupGroup {
                hash: format!("{h:016x}"),
                size,
                wasted: size * (count as u64 - 1),
                count,
                files: files.iter().map(|p| p.to_string_lossy().to_string()).collect(),
            });
        }
    }

    groups.sort_by(|a, b| b.wasted.cmp(&a.wasted));
    groups.truncate(500);
    groups
}
