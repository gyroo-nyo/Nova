#!/bin/sh
# One-time: makes a local code-signing certificate ("Nova Local Signing") in your login keychain.
# `make install` signs Nova with it, so macOS keeps the mic, Accessibility and Screen Recording
# permissions across rebuilds (ad-hoc signing changes the app's identity every build).
# It's self-signed, private to this Mac, and only used to sign Nova. Remove it any time in
# Keychain Access → login → My Certificates.
set -e
NAME="Nova Local Signing"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then echo "$NAME already exists."; exit 0; fi
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cfg" <<CFG
[req]
distinguished_name = dn
[dn]
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CFG
# macOS's own openssl (LibreSSL): its .p12 format is one `security import` can read.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$NAME" \
    -config "$TMP/cfg" -extensions ext -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" -passout pass:nova -out "$TMP/nova.p12"
security import "$TMP/nova.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P nova -T /usr/bin/codesign
echo "Done. Run 'make install', then allow Nova's permissions one last time."
