use serde::Serialize;
use std::process::Command;

#[derive(Serialize)]
pub struct Snapshot {
    /// Full snapshot name, e.g. `com.apple.TimeMachine.2024-01-01-123456.local`.
    pub name: String,
    /// The timestamp id used with `tmutil deletelocalsnapshots`.
    pub timestamp: String,
    /// Human-readable date, e.g. `2024-01-01 12:34:56`.
    pub date: String,
}

/// List APFS local Time Machine snapshots on the boot volume. These are hidden
/// backups that can silently consume many gigabytes of "System Data".
pub fn list_snapshots() -> Vec<Snapshot> {
    let out = match Command::new("tmutil")
        .arg("listlocalsnapshots")
        .arg("/")
        .output()
    {
        Ok(o) => o,
        Err(_) => return Vec::new(),
    };
    let text = String::from_utf8_lossy(&out.stdout);

    let mut snaps = Vec::new();
    for line in text.lines() {
        let line = line.trim();
        let prefix = "com.apple.TimeMachine.";
        if let Some(rest) = line.strip_prefix(prefix) {
            // rest looks like "2024-01-01-123456.local"
            let ts = rest.strip_suffix(".local").unwrap_or(rest).to_string();
            snaps.push(Snapshot {
                name: line.to_string(),
                date: humanize(&ts),
                timestamp: ts,
            });
        }
    }
    snaps
}

/// Turn `2024-01-01-123456` into `2024-01-01 12:34:56`.
fn humanize(ts: &str) -> String {
    let parts: Vec<&str> = ts.split('-').collect();
    if parts.len() == 4 && parts[3].len() == 6 {
        let t = parts[3];
        format!(
            "{}-{}-{} {}:{}:{}",
            parts[0],
            parts[1],
            parts[2],
            &t[0..2],
            &t[2..4],
            &t[4..6]
        )
    } else {
        ts.to_string()
    }
}
