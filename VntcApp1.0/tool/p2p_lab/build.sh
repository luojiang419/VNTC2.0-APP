#!/usr/bin/env bash
set -euo pipefail

repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
baseline_ref=$1
output=$(realpath "$2")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
app="$repo/VntcApp1.0"
base="$work/baseline/VntcApp1.0/vendor/vnt-core-2.0.0"
candidate="$work/candidate"
mkdir -p "$work/baseline" "$candidate"
git -C "$repo" archive "$baseline_ref" VntcApp1.0/vendor/vnt-core-2.0.0 +    | tar -xf - -C "$work/baseline"
cp -a "$app/vendor/vnt-core-2.0.0/." "$candidate/"
mkdir -p "$base/examples"
cp "$candidate/examples/p2p_lab.rs" "$base/examples/"
cp "$app/rust/Cargo.lock" "$base/Cargo.lock"

export CARGO_TARGET_DIR="$work/target"
patch="patch.crates-io.tun-rs.path='$app/vendor/tun-rs-2.5.7'"
build() {
    cargo zigbuild --config "$patch" --manifest-path "$1/Cargo.toml" \
        --target x86_64-unknown-linux-gnu.2.36 --example p2p_lab
    strip -o "$output/p2p-$2" "$CARGO_TARGET_DIR/x86_64-unknown-linux-gnu/debug/examples/p2p_lab"
}
build "$base" baseline
cp "$base/Cargo.lock" "$candidate/Cargo.lock"
build "$candidate" adaptive
cmp "$base/Cargo.lock" "$candidate/Cargo.lock"
cp "$base/Cargo.lock" "$output/lab-Cargo.lock"
sha256sum "$output/p2p-baseline" "$output/p2p-adaptive"
