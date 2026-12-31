#!/usr/bin/env bash
set -euo pipefail

VERSION=""
OUT_DIR="dist"
SKIP_BUILD=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version=*) VERSION="${1#*=}" ;;
    --out-dir=*) OUT_DIR="${1#*=}" ;;
    --skip-build) SKIP_BUILD=1 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
  shift
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

if [[ -z "$VERSION" ]]; then
  if [[ -f "VERSION" ]]; then
    VERSION="$(tr -d ' \t\r\n' < VERSION)"
  fi
  VERSION="${VERSION:-1.0.0}"
fi
CLEAN_VERSION="${VERSION#v}"
CLEAN_VERSION="${CLEAN_VERSION#V}"

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  if [[ -f "./build.sh" ]]; then
    chmod +x ./build.sh
    ./build.sh
  else
    (cd bin && fpc -MObjFPC -Sh -O2 -obvnb bvnb.pas)
  fi
fi

if [[ ! -f "bin/bvnb" ]]; then
  echo "Error: bin/bvnb not found" >&2
  exit 1
fi

UNAME_S="$(uname -s)"
case "$UNAME_S" in
  Darwin*) OS_NAME="macos" ;;
  Linux*)  OS_NAME="linux" ;;
  *)       OS_NAME="$(echo "$UNAME_S" | tr '[:upper:]' '[:lower:]')" ;;
esac

UNAME_M="$(uname -m)"
case "$UNAME_M" in
  x86_64|amd64) ARCH_NAME="x86_64" ;;
  arm64|aarch64) ARCH_NAME="aarch64" ;;
  *) ARCH_NAME="$UNAME_M" ;;
esac

mkdir -p "$OUT_DIR"
ASSET_BASE="blaisenotebook-v${CLEAN_VERSION}-${OS_NAME}-${ARCH_NAME}"
STAGE_DIR="$OUT_DIR/_stage_${ASSET_BASE}"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/bin"

# 1. Official CLI binary
cp "bin/bvnb" "$STAGE_DIR/bin/bvnb"
chmod +x "$STAGE_DIR/bin/bvnb"

# 2. Built Frontend SPA (if available)
if [[ -d "frontend/dist" ]]; then
  mkdir -p "$STAGE_DIR/frontend"
  cp -R "frontend/dist" "$STAGE_DIR/frontend/dist"
fi

# 3. Native server binary, Python daemon & modular packages
if [[ -f "frontend/server/bin/server" ]]; then
  mkdir -p "$STAGE_DIR/frontend/server/bin"
  cp "frontend/server/bin/server" "$STAGE_DIR/frontend/server/bin/server"
  chmod +x "$STAGE_DIR/frontend/server/bin/server"
fi

for sub in kernel packages; do
  if [[ -d "frontend/server/$sub" ]]; then
    mkdir -p "$STAGE_DIR/frontend/server"
    cp -R "frontend/server/$sub" "$STAGE_DIR/frontend/server/$sub"
  fi
done

# 4. Examples, docs & installer scripts
for dir in examples docs; do
  if [[ -d "$dir" ]]; then
    cp -R "$dir" "$STAGE_DIR/$dir"
  fi
done

mkdir -p "$STAGE_DIR/scripts"
for inst in install.ps1 install.sh; do
  if [[ -f "scripts/$inst" ]]; then
    cp "scripts/$inst" "$STAGE_DIR/scripts/$inst"
  fi
done
chmod +x "$STAGE_DIR/scripts/install.sh" 2>/dev/null || true

# 5. Root metadata files & stamped VERSION
for f in demo.bynb README.md ROADMAP.md LICENSE CHANGELOG.md; do
  [[ -f "$f" ]] && cp "$f" "$STAGE_DIR/$f"
done
printf '%s\n' "$CLEAN_VERSION" > "$STAGE_DIR/VERSION"

# 6. Create tar.gz archive and SHA-256 checksums
TAR_NAME="${ASSET_BASE}.tar.gz"
TAR_PATH="${OUT_DIR}/${TAR_NAME}"
rm -f "$TAR_PATH"
tar -czf "$TAR_PATH" -C "$STAGE_DIR" .
rm -rf "$STAGE_DIR"

if command -v sha256sum >/dev/null 2>&1; then
  HASH="$(sha256sum "$TAR_PATH" | awk '{print $1}')"
else
  HASH="$(shasum -a 256 "$TAR_PATH" | awk '{print $1}')"
fi

printf '%s  %s\n' "$HASH" "$TAR_NAME" > "${TAR_PATH}.sha256"
printf '%s  %s\n' "$HASH" "$TAR_NAME" > "${OUT_DIR}/SHA256SUMS.txt"

echo "[SUCCESS] Packaged: ${TAR_PATH}"
echo "[SHA256]  ${HASH}"
