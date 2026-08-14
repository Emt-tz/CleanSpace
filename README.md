# CleanSpace

A native macOS disk-cleaner app. A Rust core scans and safely deletes cache/log/junk
locations (with a strict allow-list guard against touching anything outside them);
a SwiftUI app drives it.

Every scanned item is classified `safe` / `caution` / `risky` and carries a short,
human-readable explanation of what deleting it actually means, instead of just
showing a size and asking you to guess.

## Features

- Scans user/system caches, logs, Trash, Xcode junk (DerivedData, simulator caches,
  archives), `node_modules`/package-manager caches, browser caches, Downloads, iOS
  backups, installed Applications, hidden dotfiles (grouped by folder), and large
  files (200 MB+)
- Every item shows *why* it's safe/caution/risky to remove
- Duplicate file finder, whole-disk Storage Explorer, Time Machine snapshot cleanup,
  live Network/Memory monitors, menu-bar quick view
- All deletions are re-validated by the Rust core's safety guard regardless of what
  the UI already checked — the guard is the authority, not the UI

## Requirements

- macOS 13+
- Xcode command-line tools (Swift 5.9+)
- Rust (stable) — install via [rustup](https://rustup.rs)

## Build

```bash
./build.sh
```

This builds the Rust core (`core/`), builds the Swift app (`app/`), and assembles
a signed `CleanSpace.app` at the repo root. Open it directly, or run
`open CleanSpace.app`.

The app needs Full Disk Access (System Settings → Privacy & Security → Full Disk
Access) to read/measure protected locations. An ad-hoc signature changes on every
rebuild, which resets that grant — run `./tools/make_signing_cert.sh` once to create
a stable local signing identity so Full Disk Access persists across rebuilds.

## Project layout

- `core/` — Rust engine (scanning, safety guard, deletion, duplicates, disk/memory
  info). Exposed to Swift as a C ABI (JSON in/out) via `core/src/lib.rs`.
- `app/` — SwiftUI app. `CoreBridge.swift` is the thin wrapper over the C ABI;
  `AppState.swift` is the central observable state; everything else is views.

## License

MIT — see [LICENSE](LICENSE).
