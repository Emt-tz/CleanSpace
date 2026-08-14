use crate::model::DiskInfo;
use std::ffi::CString;
use std::mem;
use std::path::Path;

/// Query filesystem usage for a mount point using `statfs` (64-bit block counts).
pub fn disk_info(path: &str) -> Option<DiskInfo> {
    unsafe {
        let cpath = CString::new(path).ok()?;
        let mut st: libc::statfs = mem::zeroed();
        if libc::statfs(cpath.as_ptr(), &mut st) != 0 {
            return None;
        }
        let bsize = st.f_bsize as u64;
        let total = st.f_blocks * bsize;
        let free = st.f_bavail * bsize;
        let used = total.saturating_sub(free);
        Some(DiskInfo {
            mount: path.to_string(),
            name: volume_name(path),
            total,
            free,
            used,
        })
    }
}

fn volume_name(path: &str) -> String {
    if path == "/" {
        return "Macintosh HD".to_string();
    }
    Path::new(path)
        .file_name()
        .and_then(|s| s.to_str())
        .map(|s| s.to_string())
        .unwrap_or_else(|| path.to_string())
}

/// The boot volume plus any mounted external/secondary volumes under `/Volumes`.
pub fn all_disks() -> Vec<DiskInfo> {
    let mut out = Vec::new();
    if let Some(root) = disk_info("/") {
        out.push(root);
    }
    if let Ok(entries) = std::fs::read_dir("/Volumes") {
        for e in entries.flatten() {
            let p = e.path();
            // Skip the symlink that points back at the boot volume.
            if p.is_symlink() {
                continue;
            }
            if let Some(s) = p.to_str() {
                if let Some(info) = disk_info(s) {
                    out.push(info);
                }
            }
        }
    }
    out
}
