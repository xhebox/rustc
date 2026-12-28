#!/usr/bin/env bash
set -euo pipefail

# Install a prebuilt toolchain tarball from GitHub Releases and link it via rustup.
# Usage:
#   ./scripts/install.sh <github-owner/repo> <release-tag> [toolchain-name] [host-triple]

REPO="${1:?usage: install.sh <owner/repo> <tag> [toolchain-name] [host]}"
TAG="${2:?usage: install.sh <owner/repo> <tag> [toolchain-name] [host]}"
TOOLCHAIN_NAME="${3:-custom-${TAG}}"
HOST="${4:-$(rustc -vV | awk '/^host:/ { print $2 }')}"

INSTALL_BASE="${RUSTC_INSTALL_DIR:-$HOME/.local/share/custom-rustc}"
DEST="$INSTALL_BASE/${TAG}-${HOST}"
ARCHIVE="rustc-${TAG}-${HOST}.tar.xz"
BASE_URL="https://github.com/${REPO}/releases/download/${TAG}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Downloading ${BASE_URL}/${ARCHIVE} ..."
curl -fL --retry 3 -o "$TMP_DIR/$ARCHIVE" "${BASE_URL}/${ARCHIVE}"
curl -fL --retry 3 -o "$TMP_DIR/${ARCHIVE}.sha256" "${BASE_URL}/${ARCHIVE}.sha256"

if command -v sha256sum >/dev/null 2>&1; then
  (cd "$TMP_DIR" && sha256sum -c "${ARCHIVE}.sha256")
else
  (cd "$TMP_DIR" && shasum -a 256 -c "${ARCHIVE}.sha256")
fi

rm -rf "$DEST"
mkdir -p "$DEST"
tar -xf "$TMP_DIR/$ARCHIVE" -C "$DEST"

rustup toolchain link "$TOOLCHAIN_NAME" "$DEST"
echo "Linked toolchain '$TOOLCHAIN_NAME' -> $DEST"
rustup run "$TOOLCHAIN_NAME" rustc -vV
