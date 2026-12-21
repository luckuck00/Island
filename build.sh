#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=12.0
export CARGO_TARGET_DIR="$PWD/target"
# Map local paths even when the checkout is outside the home directory.
export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$HOME=/home/builder"$'\x1f'"--remap-path-prefix=$PWD=/project"
cargo +stable test --locked
cargo +stable build --locked --release
A="build/Island.app/Contents"
if [[ -d "$A/Resources/Transfer" ]]; then
  echo "Refusing to build over a personal transfer bundle." >&2
  exit 1
fi
mkdir -p "$A/MacOS" "$A/Resources"
cp LICENSE RUST-LIBRARY.html THIRD_PARTY_NOTICES.txt "$A/Resources/"
cp Info.plist "$A/"
swiftc -O -target arm64-apple-macosx12.0 -swift-version 5 -module-cache-path "$CARGO_TARGET_DIR/modules" -import-objc-header ui/bridge.h ui/*.swift -framework IOKit -framework EventKit -framework Carbon -framework CoreAudio -framework IOBluetooth -framework Vision -framework CoreImage "$CARGO_TARGET_DIR/release/libisland.a" -o "$A/MacOS/Island"
xcrun strip -S -x "$A/MacOS/Island"
if LC_ALL=C grep -aFq -e "$HOME/" -e "$PWD/" -e "/Users/" -e "/private/var/folders/" "$A/MacOS/Island"; then
  echo "Local path detected in the executable. Check the build before sharing." >&2
  exit 1
fi
codesign --force --sign - "build/Island.app"
codesign --verify --strict "build/Island.app"
