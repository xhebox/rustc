#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="${1:-$ROOT_DIR/work}"

# shellcheck source=../upstream.env
source "$ROOT_DIR/upstream.env"

ARCHIVE="$WORK_DIR/rustc-nightly-src-${NIGHTLY_DATE}.tar.xz"
SRC_DIR="$WORK_DIR/src"

mkdir -p "$WORK_DIR"

if [[ ! -f "$ARCHIVE" ]]; then
  echo "Downloading $SRC_URL ..."
  curl -fL --retry 3 --retry-delay 2 -o "$ARCHIVE.tmp" "$SRC_URL"
  mv "$ARCHIVE.tmp" "$ARCHIVE"
fi

if command -v sha256sum >/dev/null 2>&1; then
  echo "$SRC_SHA256  $ARCHIVE" | sha256sum -c -
else
  echo "$SRC_SHA256  $ARCHIVE" | shasum -a 256 -c -
fi

rm -rf "$SRC_DIR"
mkdir -p "$SRC_DIR"
tar -xf "$ARCHIVE" --strip-components=1 -C "$SRC_DIR"

shopt -s nullglob
patches=("$ROOT_DIR"/patches/*.patch)
shopt -u nullglob

if (( ${#patches[@]} > 0 )); then
  for p in "${patches[@]}"; do
    echo "Applying $(basename "$p") ..."
    patch -p1 -d "$SRC_DIR" < "$p"
  done
else
  echo "No patches in patches/; building clean pinned upstream $NIGHTLY_DATE."
fi

cp "$ROOT_DIR/bootstrap.toml" "$SRC_DIR/bootstrap.toml"
echo "Source tree ready at $SRC_DIR"
