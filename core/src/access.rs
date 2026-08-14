use crate::util::home;
use std::path::PathBuf;

/// Detect whether this process has Full Disk Access.
///
/// The TCC databases are readable only by processes that have been granted
/// Full Disk Access, so successfully opening one is a reliable probe. We try the
/// per-user database first, then the system one.
pub fn has_full_disk_access() -> bool {
    let probes: [PathBuf; 2] = [
        home().join("Library/Application Support/com.apple.TCC/TCC.db"),
        PathBuf::from("/Library/Application Support/com.apple.TCC/TCC.db"),
    ];
    for p in probes {
        // `File::open` fails with PermissionDenied when FDA is absent, and
        // succeeds when it's granted.
        if std::fs::File::open(&p).is_ok() {
            return true;
        }
    }
    false
}
