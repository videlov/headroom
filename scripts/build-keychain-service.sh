#!/bin/bash

# Build and sign Headroom's keychain service into Resources/HeadroomKeychain.xpc, which
# build.sh copies into every build unchanged. Run it only when KeychainService/ or
# Sources/KeychainServiceProtocol.swift change: a new service has a new code hash, and macOS
# asks once more before it hands over the items the old one created. Signed with
# SIGNING_IDENTITY (default: "videlov Code Signing"); the service only accepts Headroom signed
# with the certificate in callerRequirement (KeychainService/main.swift).
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="Resources/HeadroomKeychain.xpc"
IDENTITY="${SIGNING_IDENTITY:-videlov Code Signing}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/HeadroomKeychain.xpc/Contents/MacOS"
cp KeychainService/Info.plist "$WORK/HeadroomKeychain.xpc/Contents/"
for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
        -o "$WORK/HeadroomKeychain-$arch" \
        KeychainService/main.swift Sources/KeychainServiceProtocol.swift
done
lipo -create -output "$WORK/HeadroomKeychain.xpc/Contents/MacOS/HeadroomKeychain" \
    "$WORK/HeadroomKeychain-arm64" "$WORK/HeadroomKeychain-x86_64"
xattr -cr "$WORK/HeadroomKeychain.xpc"
codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$WORK/HeadroomKeychain.xpc"
codesign --verify --strict "$WORK/HeadroomKeychain.xpc"

rm -rf "$OUT"
ditto "$WORK/HeadroomKeychain.xpc" "$OUT"
echo "✅ $OUT, signed with \"$IDENTITY\""
codesign -d -v "$OUT" 2>&1 | grep -E '^(CDHash|Identifier)='
