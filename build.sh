#!/bin/bash
# Build CleanSpace end-to-end: Rust core -> Swift app -> .app bundle.
set -euo pipefail

export PATH="/opt/homebrew/bin:$PATH"
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/CleanSpace.app"

echo "==> Building Rust core (release)…"
( cd "$ROOT/core" && cargo build --release )

echo "==> Building Swift app (release)…"
( cd "$ROOT/app" && swift build -c release )

BIN="$ROOT/app/.build/release/CleanSpace"
if [[ ! -f "$BIN" ]]; then
    echo "error: built binary not found at $BIN" >&2
    exit 1
fi

# Regenerate the app icon if missing.
if [[ ! -f "$ROOT/AppIcon.icns" ]]; then
    echo "==> Generating app icon…"
    swift "$ROOT/tools/make_icon.swift" "$ROOT/AppIcon.iconset"
    iconutil -c icns "$ROOT/AppIcon.iconset" -o "$ROOT/AppIcon.icns"
fi

echo "==> Assembling $APP …"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CleanSpace"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
[[ -f "$ROOT/AppIcon.icns" ]] && cp "$ROOT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Sign locally. Use a real self-signed identity if one named "CleanSpace Local"
# exists in the keychain (stable signature → Full Disk Access persists across
# rebuilds); otherwise fall back to an ad-hoc signature. Either way it's signed
# for personal local use.
SIGN_ID="-"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "CleanSpace Local"; then
    SIGN_ID="CleanSpace Local"
    echo "==> Signing with self-signed identity 'CleanSpace Local'…"
else
    echo "==> Signing ad-hoc (run tools/make_signing_cert.sh once for a stable identity)…"
fi
codesign --force --deep --identifier com.cleanspace.app --sign "$SIGN_ID" "$APP"
echo "==> Verifying signature…"
codesign --verify --strict "$APP" && codesign -dvv "$APP" 2>&1 | grep -E "Identifier|Signature|Authority" | head -4

echo "==> Done: $APP"
