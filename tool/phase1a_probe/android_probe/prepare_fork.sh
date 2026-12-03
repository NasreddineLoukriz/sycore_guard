#!/usr/bin/env bash
# Build a local hf_tokenizers fork that can ship the manually cross-compiled
# Android arm64 libtokenizers_ffi.so. Upstream refuses Android on purpose.
#
# Run from tool/phase1a_probe/android_probe. The fork is written to
# ../hf_tokenizers_local (git-ignored) and is what pubspec.yaml points at.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fork="$here/../hf_tokenizers_local"
cache="${PUB_CACHE:-$HOME/.pub-cache}/hosted/pub.dev/hf_tokenizers-1.2.3"
so="$cache/native/tokenizers_ffi/target/aarch64-linux-android/release/libtokenizers_ffi.so"

if [[ ! -d "$cache" ]]; then
  echo "hf_tokenizers 1.2.3 is not in the pub cache. Run 'flutter pub cache add hf_tokenizers' first." >&2
  exit 1
fi
if [[ ! -f "$so" ]]; then
  cat >&2 <<'EOF'
No Android arm64 libtokenizers_ffi.so found in the pub cache.

It has to be cross-compiled once from native/tokenizers_ffi with the Android
NDK (r28c, API 21) and left at:

  $cache/native/tokenizers_ffi/target/aarch64-linux-android/release/libtokenizers_ffi.so

That binary is not published by hf_tokenizers. See MOBILE-FEASIBILITY.md in the
package and the Phase 1a Android report for the commands used.
EOF
  exit 1
fi

rm -rf "$fork"
mkdir -p "$fork"
tar -C "$cache" --exclude='native/tokenizers_ffi/target' -cf - . | tar -C "$fork" -xf -
mkdir -p "$fork/native/tokenizers_ffi/target/aarch64-linux-android/release"
cp "$so" "$fork/native/tokenizers_ffi/target/aarch64-linux-android/release/"

patch -p1 -d "$fork" < "$here/hf_tokenizers_android.patch"
echo "Fork ready at $fork"
