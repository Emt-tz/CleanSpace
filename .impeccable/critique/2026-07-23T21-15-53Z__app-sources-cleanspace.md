---
target: CleanSpace SwiftUI app
total_score: 27
p0_count: 1
p1_count: 2
timestamp: 2026-07-23T21-15-53Z
slug: app-sources-cleanspace
---
# CleanSpace — Design Critique

Method: dual-agent (A: design review · B: technical/data-model audit). ⚠️ Deterministic web detector N/A: native SwiftUI app, no markup to scan.

## Design Health: 27/40 — "Acceptable, needs work"

Strong on error recovery/prevention and native idioms; weak on information architecture and real-world mapping — exactly where a disk tool must win. AI-slop verdict: MODERATE-HIGH (hero-metric card, identical tinted card grid, rainbow-icon sameness across screens).

## The core failure
The Overview answers the wrong question. It shows Used/Free/Total + a "Reclaimable" junk number, but NEVER decomposes `used` into where space actually went. No System Data figure, no Documents/Downloads folder sizes, no treemap. A user with 207GB System Data + 170GB Documents lands on "Reclaimable: 3GB" and feels misled. The one tool that could show it (Storage Explorer) is buried under "Tools"; the Applications view has no sidebar entry at all.

## Root causes (4 reported issues)
1. System Data invisible: no whole-disk residual accounting anywhere. Only 12 hard-coded junk categories; nothing computes `used − Σ(categories)`.
2. Documents invisible: no category scans ~/Documents; large_files only catches individual files ≥200MB.
3. Menu-bar "small window": `.menuBarExtraStyle(.window)` renders a floating panel instead of a standard menu.
4. Negative-Y window: one-shot fit gated by fittedWindows races SwiftUI's contentMinSize resize; window grows upward past visibleFrame.maxY with no origin clamp.

## Additional bugs
- totalReclaimable sums frozen totalSize (stale after delete) and includes Apps/Backups/Downloads as "reclaimable".
- Downloads >200MB files double-counted in `downloads` + `large_files`.
- disk used uses f_bavail (root-reserved blocks inflate "Used").
