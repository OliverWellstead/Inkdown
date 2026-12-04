#!/usr/bin/env bash
# Builds the Rust vault backend that the SwiftUI app links against.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"
MANIFEST="$ROOT/Backend/Cargo.toml"

if [[ "$CONFIG" == "debug" ]]; then
    cargo build --manifest-path "$MANIFEST"
    LIBRARY="$ROOT/Backend/target/debug/libinkdown_backend.a"
else
    cargo build --manifest-path "$MANIFEST" --release
    LIBRARY="$ROOT/Backend/target/release/libinkdown_backend.a"
fi

if [[ ! -f "$LIBRARY" ]]; then
    echo "The Rust backend did not produce $LIBRARY" >&2
    exit 1
fi

echo "Built $LIBRARY"
