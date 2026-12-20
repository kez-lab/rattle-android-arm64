#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UPSTREAM_DIR="$ROOT/rattle-upstream"
RATTLE_REPO="${RATTLE_REPO:-https://github.com/anthropics/rattle.git}"
RATTLE_COMMIT="${RATTLE_COMMIT:-3237c1496bb7566637d2bacf51c67d8c984d4e56}"
RUST_CHANNEL="nightly-2026-08-15"

if [ ! -f "$UPSTREAM_DIR/antt/Cargo.toml" ]; then
  echo "[1/3] Fetching sparse AnTT checkout from $RATTLE_REPO @ $RATTLE_COMMIT..."
  rm -rf "$UPSTREAM_DIR"
  mkdir -p "$UPSTREAM_DIR"
  git -C "$UPSTREAM_DIR" init -q
  git -C "$UPSTREAM_DIR" remote add origin "$RATTLE_REPO"
  git -C "$UPSTREAM_DIR" sparse-checkout init --no-cone
  cat <<'EOF' > "$UPSTREAM_DIR/.git/info/sparse-checkout"
/README.md
/LICENSE
/antt/*
!/antt/mathlib/
!/antt/bench/
!/antt/fixtures/
EOF
  git -C "$UPSTREAM_DIR" fetch --depth 1 --filter=blob:none origin "$RATTLE_COMMIT"
  git -C "$UPSTREAM_DIR" checkout -q FETCH_HEAD
else
  echo "[1/3] Reusing existing sparse AnTT checkout at $UPSTREAM_DIR"
fi

if command -v rustup >/dev/null 2>&1; then
  echo "[2/3] Ensuring Rust toolchain ($RUST_CHANNEL) is installed..."
  rustup toolchain install "$RUST_CHANNEL" --profile minimal >/dev/null
else
  echo "error: rustup is required to build AnTT (https://rustup.rs)" >&2
  exit 1
fi

echo "[3/3] Building AnTT kernel natively..."
(
  cd "$UPSTREAM_DIR/antt"
  cargo +"$RUST_CHANNEL" build --bin antt
)

ANTT_BIN="$UPSTREAM_DIR/antt/target/debug/antt"
echo "SUCCESS: AnTT proof assistant ready at $ANTT_BIN"
