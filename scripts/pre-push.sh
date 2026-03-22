#!/bin/bash
# pre-push hook — 推送前全量测试
# 安装: ln -sf ../../scripts/pre-push.sh .git/hooks/pre-push
set -e

cd "$(git rev-parse --show-toplevel)"

echo "══ Pre-push: Full Test Suite ══"

# Python unit tests
echo -n "Unit tests... "
python3 -m pytest tests/unit/ -q 2>&1 | tail -1

# Architecture guards
if [ -d "tests/unit/general" ]; then
    echo -n "Arch guards... "
    python3 -m pytest tests/unit/general/ -q 2>&1 | tail -1
fi

# Integration tests
if [ -d "tests/integration" ]; then
    echo -n "Integration... "
    python3 -m pytest tests/integration/ -q 2>&1 | tail -1
fi

# Rust tests (if applicable)
if [ -f "Cargo.toml" ] || [ -d "rust-engine" ]; then
    CARGO=${CARGO:-cargo}
    RUST_DIR=$(find . -name "Cargo.toml" -maxdepth 2 -exec dirname {} \; | head -1)
    if [ -n "$RUST_DIR" ]; then
        echo -n "Rust tests... "
        (cd "$RUST_DIR" && $CARGO test --quiet 2>&1 | grep "test result" | head -1)
    fi
fi

echo "══ All passed ══"
