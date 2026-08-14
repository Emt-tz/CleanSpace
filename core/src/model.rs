use serde::{Deserialize, Serialize};

/// Safety classification for a scannable / deletable item.
/// - `safe`    : app-managed cache/log/trash, regenerated automatically.
/// - `caution` : reclaimable but may cost time to rebuild or is user data.
/// - `risky`   : deleting can lose real data (backups, large user files).
#[derive(Serialize, Clone)]
pub struct ScanItem {
    pub path: String,
    pub name: String,
    pub size: u64,
    pub is_dir: bool,
    pub safety: String,
    pub category: String,
    /// True when the directory could not be read (permission denied) — used to
    /// distinguish "empty / 0 bytes" from "needs Full Disk Access".
    #[serde(default)]
    pub denied: bool,
    /// Short, human-readable explanation of what deleting this item means,
    /// generated locally by category/path heuristics (no network, no LLM).
    #[serde(default)]
    pub reason: String,
}

#[derive(Serialize, Clone)]
pub struct CategoryResult {
    pub id: String,
    pub name: String,
    pub description: String,
    pub icon: String,
    pub safety: String,
    pub total_size: u64,
    pub needs_permission: bool,
    pub items: Vec<ScanItem>,
}

#[derive(Serialize)]
pub struct ScanResult {
    pub categories: Vec<CategoryResult>,
    pub total_reclaimable: u64,
    pub errors: Vec<String>,
}

#[derive(Serialize)]
pub struct DiskInfo {
    pub mount: String,
    pub name: String,
    pub total: u64,
    pub free: u64,
    pub used: u64,
}

#[derive(Serialize)]
pub struct DeleteError {
    pub path: String,
    pub error: String,
}

#[derive(Serialize)]
pub struct DeleteResult {
    pub freed: u64,
    pub deleted: Vec<String>,
    pub failed: Vec<DeleteError>,
}

#[derive(Deserialize)]
pub struct DeleteRequest {
    pub paths: Vec<String>,
    /// Sizes already known by the caller (from the scan that produced these
    /// paths), same order/length as `paths`. When present, deletion skips the
    /// redundant pre-delete `stat`/walk to compute "freed" bytes — the biggest
    /// single win for large deletions (a multi-GB `node_modules` or `.gradle`
    /// would otherwise be walked twice: once to size it, once to remove it).
    #[serde(default)]
    pub sizes: Option<Vec<u64>>,
}
