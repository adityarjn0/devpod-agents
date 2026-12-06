#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="${1:-$HOME/.local/share/devpod-agents-bin}"
PODMAN_BIN="${PODMAN_BIN:-}"
if [ -z "$PODMAN_BIN" ]; then
  if [ -x /opt/podman/bin/podman ]; then
    PODMAN_BIN="/opt/podman/bin/podman"
  else
    PODMAN_BIN="$(command -v podman || true)"
  fi
fi

if [ -z "$PODMAN_BIN" ]; then
  echo "Error: podman binary not found." >&2
  exit 1
fi

mkdir -p "$TARGET_DIR/bin"
chmod 755 "$TARGET_DIR" "$TARGET_DIR/bin"

"$PODMAN_BIN" run --rm \
  --mount "type=bind,source=$TARGET_DIR,target=/out" \
  mcr.microsoft.com/devcontainers/javascript-node:latest \
  bash -euo pipefail -c '
    export SHELL=/bin/bash
    export HOME="/out/.work-home"
    export TMPDIR="/out/.work-tmp"
    stage="/out/.work-stage"
    cleanup() {
      rm -rf "/out/.work-home" "/out/.work-tmp" "/out/.work-stage"
    }
    trap cleanup EXIT
    cleanup
    mkdir -p "$HOME/.local/bin" "$TMPDIR" "$stage" /out/bin
    export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$PATH"

    echo "==> Installing Codex CLI..."
    curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh
    for b in codex codex-code-mode-host codex-exec-server; do
      src="$HOME/.codex/packages/standalone/current/bin/$b"
      if [ -x "$src" ]; then
        cp -L "$src" "$stage/$b"
      elif command -v "$b" >/dev/null 2>&1; then
        cp -L "$(command -v "$b")" "$stage/$b"
      fi
    done

    echo "==> Installing Antigravity CLI (agy)..."
    curl -fsSL https://antigravity.google/cli/install.sh | bash
    cp -L "$HOME/.local/bin/agy" "$stage/agy"

    echo "==> Installing OpenCode v2 CLI..."
    curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
    cp -L "$HOME/.opencode/bin/opencode" "$stage/opencode"

    echo "==> Installing static ripgrep (rg)..."
    arch="$(uname -m)"
    case "$arch" in
      aarch64|arm64) target="aarch64-unknown-linux-musl" ;;
      x86_64|amd64)  target="x86_64-unknown-linux-musl" ;;
      *) echo "Unsupported arch: $arch" >&2; exit 1 ;;
    esac
    tag="$(curl -fsSL https://api.github.com/repos/BurntSushi/ripgrep/releases/latest 2>/dev/null | sed -n "s/.*\"tag_name\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1 || true)"
    if [ -z "$tag" ]; then
      tag="15.2.0"
    fi
    rg_url="https://github.com/BurntSushi/ripgrep/releases/download/${tag}/ripgrep-${tag}-${target}.tar.gz"
    mkdir -p "$TMPDIR/rg-dl"
    curl -fsSL "$rg_url" -o "$TMPDIR/rg-dl/rg.tar.gz"
    tar -xzf "$TMPDIR/rg-dl/rg.tar.gz" -C "$TMPDIR/rg-dl"
    cp "$TMPDIR/rg-dl/ripgrep-${tag}-${target}/rg" "$stage/rg"
    rm -rf "$TMPDIR/rg-dl"

    chmod 755 "$stage"/*
    for bin_path in "$stage"/*; do
      name="$(basename "$bin_path")"
      tmp_dst="/out/bin/.${name}.tmp.$$"
      cp "$bin_path" "$tmp_dst"
      chmod 755 "$tmp_dst"
      mv -f "$tmp_dst" "/out/bin/$name"
    done
    chmod 755 /out /out/bin

    echo "=== Shared Binaries Installed ==="
    ls -lh /out/bin
    for name in rg codex agy opencode; do
      echo "$name: $("/out/bin/$name" --version | head -n 1)"
    done
  '
