#!/bin/bash
# Create a stable self-signed code-signing identity named "CleanSpace Local" in
# your login keychain. Run this ONCE if you want Full Disk Access to persist
# across rebuilds (an ad-hoc signature changes every build and resets the grant).
#
#   ./tools/make_signing_cert.sh      # you'll be asked to allow keychain access
#   ./build.sh                         # now signs with the stable identity
#
# It only touches your login keychain and never needs the network.
set -e

NAME="CleanSpace Local"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "$NAME"; then
    echo "Identity '$NAME' already exists. Nothing to do."
    exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> Generating self-signed code-signing certificate…"
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
    -subj "/CN=$NAME" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" \
    -addext "basicConstraints=critical,CA:false"

openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/id.p12" -passout pass:cleanspace -name "$NAME"

echo "==> Importing into login keychain (allow access when prompted)…"
security import "$TMP/id.p12" -k "$KEYCHAIN" -P cleanspace -T /usr/bin/codesign

echo "==> Trusting the certificate for code signing…"
security add-trusted-cert -r trustAsRoot -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem" || \
    echo "   (trust step skipped — signing may still work)"

echo "==> Done. Now run: ./build.sh"
