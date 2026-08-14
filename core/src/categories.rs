use crate::model::{CategoryResult, ScanItem};
use crate::scanner::{entry_size_checked, find_large_files, find_named_dirs, list_children};
use crate::util::{expand, home};
use std::path::Path;

/// Static metadata describing every cleanable category the app knows about.
pub struct CategoryDef {
    pub id: &'static str,
    pub name: &'static str,
    pub description: &'static str,
    pub icon: &'static str,   // SF Symbol name for the Swift UI
    pub safety: &'static str, // default safety for items in this category
    pub needs_permission: bool, // may require Full Disk Access / admin
}

pub const CATEGORIES: &[CategoryDef] = &[
    CategoryDef {
        id: "user_caches",
        name: "User Caches",
        description: "App caches in your Library. Rebuilt automatically when needed.",
        icon: "shippingbox",
        safety: "safe",
        needs_permission: false,
    },
    CategoryDef {
        id: "system_caches",
        name: "System Caches",
        description: "Shared caches in /Library/Caches. May require admin rights.",
        icon: "gearshape.2",
        safety: "caution",
        needs_permission: true,
    },
    CategoryDef {
        id: "user_logs",
        name: "User Logs",
        description: "Diagnostic logs written by your apps.",
        icon: "doc.text",
        safety: "safe",
        needs_permission: false,
    },
    CategoryDef {
        id: "system_logs",
        name: "System Logs",
        description: "System diagnostic logs in /private/var/log. May require admin.",
        icon: "doc.text.magnifyingglass",
        safety: "caution",
        needs_permission: true,
    },
    CategoryDef {
        id: "trash",
        name: "Trash",
        description: "Files already in your Trash bin.",
        icon: "trash",
        safety: "safe",
        needs_permission: false,
    },
    CategoryDef {
        id: "xcode",
        name: "Xcode Junk",
        description: "DerivedData, device support, simulator caches & archives.",
        icon: "hammer",
        safety: "safe",
        needs_permission: false,
    },
    CategoryDef {
        id: "dev_junk",
        name: "Developer Junk",
        description: "node_modules folders and package-manager caches (reinstallable).",
        icon: "chevron.left.forwardslash.chevron.right",
        safety: "caution",
        needs_permission: false,
    },
    CategoryDef {
        id: "browser_caches",
        name: "Browser Caches",
        description: "Chrome, Firefox and other browser cache stores.",
        icon: "safari",
        safety: "safe",
        needs_permission: false,
    },
    CategoryDef {
        id: "downloads",
        name: "Downloads",
        description: "Everything in your Downloads folder — review before removing.",
        icon: "arrow.down.circle",
        safety: "caution",
        needs_permission: false,
    },
    CategoryDef {
        id: "ios_backups",
        name: "iOS Backups",
        description: "Local iPhone/iPad backups. Deleting loses the backup!",
        icon: "iphone",
        safety: "risky",
        needs_permission: false,
    },
    CategoryDef {
        id: "applications",
        name: "Applications",
        description: "Installed apps by size. Uninstall removes the app and its leftover files.",
        icon: "app.badge",
        safety: "caution",
        needs_permission: false,
    },
    CategoryDef {
        id: "hidden_files",
        name: "Hidden Files",
        description: "Dotfiles and dot-directories in your home folder not already covered by another category.",
        icon: "eye.slash",
        safety: "caution",
        needs_permission: false,
    },
    CategoryDef {
        id: "large_files",
        name: "Large Files",
        description: "Files over 200 MB in your home folder. Your personal data.",
        icon: "doc.badge.ellipsis",
        safety: "risky",
        needs_permission: false,
    },
];

/// Run the scan for a single category id and return its result.
pub fn scan_category(id: &str) -> CategoryResult {
    let def = CATEGORIES
        .iter()
        .find(|c| c.id == id)
        .unwrap_or(&CATEGORIES[0]);

    let items = match id {
        "user_caches" => list_children(&expand("~/Library/Caches"), id, def.safety),
        "system_caches" => list_children(Path::new("/Library/Caches"), id, def.safety),
        "user_logs" => list_children(&expand("~/Library/Logs"), id, def.safety),
        "system_logs" => list_children(Path::new("/private/var/log"), id, def.safety),
        "trash" => list_children(&expand("~/.Trash"), id, def.safety),
        "xcode" => {
            let mut v = Vec::new();
            v.extend(list_children(
                &expand("~/Library/Developer/Xcode/DerivedData"),
                id,
                "safe",
            ));
            v.extend(list_children(
                &expand("~/Library/Developer/Xcode/iOS DeviceSupport"),
                id,
                "caution",
            ));
            v.extend(list_children(
                &expand("~/Library/Developer/Xcode/watchOS DeviceSupport"),
                id,
                "caution",
            ));
            v.extend(list_children(
                &expand("~/Library/Developer/CoreSimulator/Caches"),
                id,
                "safe",
            ));
            v.extend(list_children(
                &expand("~/Library/Developer/Xcode/Archives"),
                id,
                "caution",
            ));
            v.sort_by(|a, b| b.size.cmp(&a.size));
            v
        }
        "dev_junk" => {
            let mut v = find_named_dirs(&home(), "node_modules", 5, id, "caution");
            v.extend(list_children(&expand("~/.npm"), id, "safe"));
            v.extend(list_children(&expand("~/.cache"), id, "safe"));
            v.sort_by(|a, b| b.size.cmp(&a.size));
            v.truncate(300);
            v
        }
        "browser_caches" => {
            let mut v = Vec::new();
            let roots = [
                "~/Library/Caches/Google/Chrome",
                "~/Library/Caches/com.google.Chrome",
                "~/Library/Caches/Firefox",
                "~/Library/Caches/com.apple.Safari",
                "~/Library/Caches/BraveSoftware",
                "~/Library/Caches/com.microsoft.edgemac",
            ];
            for r in roots {
                v.extend(list_children(&expand(r), id, def.safety));
            }
            v.sort_by(|a, b| b.size.cmp(&a.size));
            v
        }
        "downloads" => list_children(&expand("~/Downloads"), id, def.safety),
        "ios_backups" => list_children(
            &expand("~/Library/Application Support/MobileSync/Backup"),
            id,
            def.safety,
        ),
        "applications" => {
            let mut v = list_children(Path::new("/Applications"), id, def.safety);
            v.extend(list_children(&expand("~/Applications"), id, def.safety));
            // Only surface actual app bundles, largest first.
            v.retain(|i| i.path.ends_with(".app"));
            v.sort_by(|a, b| b.size.cmp(&a.size));
            v
        }
        "large_files" => find_large_files(&home(), 200 * 1024 * 1024, 5, id, def.safety),
        "hidden_files" => {
            // Top-level dotfiles/dot-directories directly under $HOME, excluding
            // names already claimed by another category's scan path so nothing
            // is double-counted: .Trash/.Trashes -> trash, .npm/.cache -> dev_junk.
            const EXCLUDE: &[&str] = &[".Trash", ".Trashes", ".npm", ".cache"];
            let h = home();
            let mut v = Vec::new();
            if let Ok(entries) = std::fs::read_dir(&h) {
                for e in entries.flatten() {
                    let name = e.file_name();
                    let name_str = name.to_string_lossy().to_string();
                    if !name_str.starts_with('.') || EXCLUDE.contains(&name_str.as_str()) {
                        continue;
                    }
                    let path = e.path();
                    let (size, denied) = entry_size_checked(&path);
                    if size == 0 && !denied {
                        continue;
                    }
                    let is_dir = e.file_type().map(|t| t.is_dir()).unwrap_or(false);
                    v.push(ScanItem {
                        path: path.to_string_lossy().to_string(),
                        name: name_str,
                        size,
                        is_dir,
                        safety: def.safety.to_string(),
                        category: id.to_string(),
                        denied,
                    });
                }
            }
            v.sort_by(|a, b| b.size.cmp(&a.size));
            v
        }
        _ => Vec::new(),
    };

    let total: u64 = items.iter().map(|i| i.size).sum();

    CategoryResult {
        id: def.id.to_string(),
        name: def.name.to_string(),
        description: def.description.to_string(),
        icon: def.icon.to_string(),
        safety: def.safety.to_string(),
        total_size: total,
        needs_permission: def.needs_permission,
        items,
    }
}
