#!/usr/bin/env bash
# Rebuilds the XCFramework from the current Rust implementation without
# regenerating Swift bindings.
#
# ONLY safe when changes are purely internal Rust (no edits to #[uniffi::export]
# signatures, FfiAction/FfiActivity/FfiError types, or anything in types.rs).
# If anything in the FFI surface changed, use regen-bindings.sh instead —
# UniFFI embeds interface checksums in both the Swift bindings and the compiled
# library, and a mismatch causes a fatal crash at launch.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

echo "==> Building release targets..."
cargo build --release --target aarch64-apple-ios
cargo build --release --target aarch64-apple-ios-sim
cargo build --release --target aarch64-apple-darwin
cargo build --release --target x86_64-apple-darwin

scripts/assemble-xcframework.sh

echo "Done."
