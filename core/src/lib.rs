//! CleanSpace core — the Rust engine behind the SwiftUI app.
//!
//! Everything crosses the FFI boundary as JSON strings: the Swift side passes
//! C strings in and receives newly-allocated C strings out, which it must hand
//! back to [`cs_free_string`]. This keeps the ABI tiny and the memory rules
//! unambiguous.

mod access;
mod apps;
mod categories;
mod disk;
mod duplicates;
mod mem;
mod model;
mod net;
mod safety;
mod scanner;
mod snapshots;
mod util;

use model::{DeleteError, DeleteRequest, DeleteResult, ScanResult};
use scanner::entry_size;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::Path;

/// Convert an owned `String` into a heap C string for the caller to free.
fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

/// Safely read an incoming C string into a Rust `&str`.
unsafe fn from_c<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    CStr::from_ptr(ptr).to_str().ok()
}

/// JSON array of all mounted volumes and their usage.
#[no_mangle]
pub extern "C" fn cs_disk_summary() -> *mut c_char {
    let disks = disk::all_disks();
    to_c_string(serde_json::to_string(&disks).unwrap_or_else(|_| "[]".into()))
}

/// JSON list of the category metadata (ids, names, icons) without scanning.
#[no_mangle]
pub extern "C" fn cs_categories() -> *mut c_char {
    let list: Vec<_> = categories::CATEGORIES
        .iter()
        .map(|c| {
            serde_json::json!({
                "id": c.id,
                "name": c.name,
                "description": c.description,
                "icon": c.icon,
                "safety": c.safety,
                "needs_permission": c.needs_permission,
            })
        })
        .collect();
    to_c_string(serde_json::to_string(&list).unwrap_or_else(|_| "[]".into()))
}

/// Scan a single category by id. Returns a JSON `CategoryResult`.
#[no_mangle]
pub extern "C" fn cs_scan_category(id: *const c_char) -> *mut c_char {
    let id = match unsafe { from_c(id) } {
        Some(s) => s,
        None => return to_c_string("{}".into()),
    };
    let result = categories::scan_category(id);
    to_c_string(serde_json::to_string(&result).unwrap_or_else(|_| "{}".into()))
}

/// Scan every category. Returns a JSON `ScanResult`.
#[no_mangle]
pub extern "C" fn cs_scan_all() -> *mut c_char {
    let mut cats = Vec::new();
    for def in categories::CATEGORIES {
        cats.push(categories::scan_category(def.id));
    }
    let total = cats.iter().map(|c| c.total_size).sum();
    let result = ScanResult {
        categories: cats,
        total_reclaimable: total,
        errors: Vec::new(),
    };
    to_c_string(serde_json::to_string(&result).unwrap_or_else(|_| "{}".into()))
}

/// Delete a set of paths (JSON `{ "paths": [...] }`). Every path is re-validated
/// through the safety guard here — the UI's checks are advisory; this is the
/// authority. Returns a JSON `DeleteResult`.
#[no_mangle]
pub extern "C" fn cs_delete(request: *const c_char) -> *mut c_char {
    let raw = match unsafe { from_c(request) } {
        Some(s) => s,
        None => return to_c_string("{}".into()),
    };
    let req: DeleteRequest = match serde_json::from_str(raw) {
        Ok(r) => r,
        Err(e) => {
            let err = DeleteResult {
                freed: 0,
                deleted: Vec::new(),
                failed: vec![DeleteError {
                    path: String::new(),
                    error: format!("bad request: {e}"),
                }],
            };
            return to_c_string(serde_json::to_string(&err).unwrap_or_default());
        }
    };

    let known_sizes = req.sizes.filter(|s| s.len() == req.paths.len());
    let outcomes = delete_paths_parallel(req.paths, known_sizes, safety::deletion_allowed);

    let mut freed = 0u64;
    let mut deleted = Vec::new();
    let mut failed = Vec::new();
    for outcome in outcomes {
        match outcome {
            Ok((p, size)) => {
                freed += size;
                deleted.push(p);
            }
            Err(e) => failed.push(e),
        }
    }

    let result = DeleteResult { freed, deleted, failed };
    to_c_string(serde_json::to_string(&result).unwrap_or_else(|_| "{}".into()))
}

/// Delete a batch of already-validated-elsewhere paths concurrently (one
/// rayon task per path — I/O-bound `remove_dir_all`/`remove_file` calls
/// parallelize well and dominate wall time for multi-item selections).
///
/// Each path is re-validated through `gate` regardless of caller-supplied
/// sizes — the size is only ever used for the reported "freed" total, never
/// to skip the authoritative safety check. When the caller already knows a
/// path's size (from the scan that produced it), that's used directly and
/// the redundant pre-delete walk is skipped; otherwise it falls back to
/// `entry_size`.
fn delete_paths_parallel(
    paths: Vec<String>,
    known_sizes: Option<Vec<u64>>,
    gate: impl Fn(&Path) -> Result<(), String> + Sync,
) -> Vec<Result<(String, u64), DeleteError>> {
    use rayon::prelude::*;

    let indexed: Vec<(String, Option<u64>)> = match known_sizes {
        Some(sizes) => paths.into_iter().zip(sizes.into_iter().map(Some)).collect(),
        None => paths.into_iter().map(|p| (p, None)).collect(),
    };

    indexed
        .into_par_iter()
        .map(|(p, known_size)| {
            let path = Path::new(&p);

            if let Err(reason) = gate(path) {
                return Err(DeleteError { path: p, error: reason });
            }
            if !path.exists() {
                return Err(DeleteError {
                    path: p,
                    error: "path no longer exists".into(),
                });
            }

            let size = known_size.unwrap_or_else(|| entry_size(path));
            let meta = std::fs::symlink_metadata(path);
            let outcome = match meta {
                Ok(m) if m.is_dir() => std::fs::remove_dir_all(path),
                _ => std::fs::remove_file(path),
            };

            match outcome {
                Ok(_) => Ok((p, size)),
                Err(e) => Err(DeleteError { path: p, error: e.to_string() }),
            }
        })
        .collect()
}

/// Delete a set of *individual user files* (large files, confirmed duplicates)
/// through the lighter file-level guard. Directories and system paths are
/// rejected. Returns a JSON `DeleteResult`.
#[no_mangle]
pub extern "C" fn cs_delete_files(request: *const c_char) -> *mut c_char {
    let raw = match unsafe { from_c(request) } {
        Some(s) => s,
        None => return to_c_string("{}".into()),
    };
    let req: DeleteRequest = match serde_json::from_str(raw) {
        Ok(r) => r,
        Err(e) => return to_c_string(format!("{{\"freed\":0,\"deleted\":[],\"failed\":[{{\"path\":\"\",\"error\":\"bad request: {e}\"}}]}}")),
    };

    let known_sizes = req.sizes.filter(|s| s.len() == req.paths.len());
    let outcomes = delete_paths_parallel(req.paths, known_sizes, safety::file_deletion_allowed);

    let mut freed = 0u64;
    let mut deleted = Vec::new();
    let mut failed = Vec::new();
    for outcome in outcomes {
        match outcome {
            Ok((p, size)) => {
                freed += size;
                deleted.push(p);
            }
            Err(e) => failed.push(e),
        }
    }

    let result = DeleteResult { freed, deleted, failed };
    to_c_string(serde_json::to_string(&result).unwrap_or_else(|_| "{}".into()))
}

/// Validate paths against the strict (root) guard without deleting. Returns
/// JSON `{ "allowed": [...], "refused": [{path,error}] }`. Used to prepare a
/// privileged (admin) deletion of system-owned caches/logs.
#[no_mangle]
pub extern "C" fn cs_filter_deletable(request: *const c_char) -> *mut c_char {
    let raw = match unsafe { from_c(request) } {
        Some(s) => s,
        None => return to_c_string("{\"allowed\":[],\"refused\":[]}".into()),
    };
    let req: DeleteRequest = match serde_json::from_str(raw) {
        Ok(r) => r,
        Err(_) => return to_c_string("{\"allowed\":[],\"refused\":[]}".into()),
    };
    let (allowed, refused) = safety::partition_deletable(&req.paths);
    let refused_json: Vec<_> = refused
        .into_iter()
        .map(|(path, error)| serde_json::json!({ "path": path, "error": error }))
        .collect();
    let out = serde_json::json!({ "allowed": allowed, "refused": refused_json });
    to_c_string(out.to_string())
}

/// Find duplicate files in the user's home. Returns a JSON array of groups.
#[no_mangle]
pub extern "C" fn cs_find_duplicates() -> *mut c_char {
    let groups = duplicates::find_duplicates(&util::home(), 4 * 1024 * 1024, 8);
    to_c_string(serde_json::to_string(&groups).unwrap_or_else(|_| "[]".into()))
}

/// Immediate-children size breakdown of any directory, for the Storage
/// Explorer. Takes a path, returns a JSON array of `ScanItem`, largest first.
#[no_mangle]
pub extern "C" fn cs_dir_breakdown(path: *const c_char) -> *mut c_char {
    let path = match unsafe { from_c(path) } {
        Some(s) if !s.is_empty() => s.to_string(),
        _ => "/".to_string(),
    };
    let items = scanner::dir_breakdown(Path::new(&path));
    to_c_string(serde_json::to_string(&items).unwrap_or_else(|_| "[]".into()))
}

/// Recursive on-disk size of a single directory, pruning virtual/firmlinked
/// mounts so measuring `/System` doesn't re-count the data volume. Used to
/// stream the Overview storage-map buckets one at a time. Returns JSON
/// `{ "size": N, "denied": bool }`.
#[no_mangle]
pub extern "C" fn cs_entry_size_pruned(path: *const c_char) -> *mut c_char {
    let path = match unsafe { from_c(path) } {
        Some(s) if !s.is_empty() => s.to_string(),
        _ => return to_c_string("{\"size\":0,\"denied\":false}".into()),
    };
    let (size, denied) = scanner::dir_size_cross(Path::new(&path));
    to_c_string(serde_json::json!({ "size": size, "denied": denied }).to_string())
}

/// Cheap immediate-children listing for the Storage Explorer (files sized,
/// directories left at 0 for lazy sizing). Returns a JSON array of `ScanItem`.
#[no_mangle]
pub extern "C" fn cs_list_dir(path: *const c_char) -> *mut c_char {
    let path = match unsafe { from_c(path) } {
        Some(s) if !s.is_empty() => s.to_string(),
        _ => "/".to_string(),
    };
    let items = scanner::list_dir(Path::new(&path));
    to_c_string(serde_json::to_string(&items).unwrap_or_else(|_| "[]".into()))
}

/// Recursive size of a single path plus a readability flag, as JSON
/// `{ "size": N, "denied": bool }`. Streams sizes into the Storage Explorer.
#[no_mangle]
pub extern "C" fn cs_entry_size(path: *const c_char) -> *mut c_char {
    let path = match unsafe { from_c(path) } {
        Some(s) if !s.is_empty() => s.to_string(),
        _ => return to_c_string("{\"size\":0,\"denied\":false}".into()),
    };
    let (size, denied) = scanner::entry_size_checked(Path::new(&path));
    to_c_string(serde_json::json!({ "size": size, "denied": denied }).to_string())
}

/// Whether this process currently has Full Disk Access. Returns "true"/"false".
#[no_mangle]
pub extern "C" fn cs_has_full_disk_access() -> *mut c_char {
    let ok = access::has_full_disk_access();
    to_c_string(if ok { "true" } else { "false" }.to_string())
}

/// Physical memory usage as JSON `MemoryInfo`.
#[no_mangle]
pub extern "C" fn cs_memory_info() -> *mut c_char {
    match mem::memory_info() {
        Some(info) => to_c_string(serde_json::to_string(&info).unwrap_or_else(|_| "{}".into())),
        None => to_c_string("{}".into()),
    }
}

/// Per-process network usage over ~1s as a JSON array of `NetProc`.
#[no_mangle]
pub extern "C" fn cs_network_usage() -> *mut c_char {
    let procs = net::network_usage();
    to_c_string(serde_json::to_string(&procs).unwrap_or_else(|_| "[]".into()))
}

/// APFS local Time Machine snapshots as a JSON array of `Snapshot`.
#[no_mangle]
pub extern "C" fn cs_list_snapshots() -> *mut c_char {
    let snaps = snapshots::list_snapshots();
    to_c_string(serde_json::to_string(&snaps).unwrap_or_else(|_| "[]".into()))
}

/// Uninstall apps (JSON `{ "paths": [...] }`): trash each `.app` and remove its
/// leftover support files. Returns a JSON `DeleteResult`.
#[no_mangle]
pub extern "C" fn cs_uninstall_apps(request: *const c_char) -> *mut c_char {
    let raw = match unsafe { from_c(request) } {
        Some(s) => s,
        None => return to_c_string("{}".into()),
    };
    let req: DeleteRequest = match serde_json::from_str(raw) {
        Ok(r) => r,
        Err(e) => {
            return to_c_string(format!(
                "{{\"freed\":0,\"deleted\":[],\"failed\":[{{\"path\":\"\",\"error\":\"bad request: {e}\"}}]}}"
            ))
        }
    };
    let result = apps::uninstall(&req.paths);
    to_c_string(serde_json::to_string(&result).unwrap_or_else(|_| "{}".into()))
}

/// Free a string previously returned by any `cs_*` function.
#[no_mangle]
pub extern "C" fn cs_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            drop(CString::from_raw(ptr));
        }
    }
}
