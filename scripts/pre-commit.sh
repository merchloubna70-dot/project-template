#!/bin/bash
# 通用 pre-commit hook — 按文件类型触发门禁
# 移植自 CineOS unified-pre-commit.sh
#
# 安装: ln -sf ../../scripts/pre-commit.sh .git/hooks/pre-commit

set -e

PROJECT_DIR=$(git rev-parse --show-toplevel)
cd "$PROJECT_DIR"

# ── 检测改动文件类型 ──
PY_FILES=$(git diff --cached --name-only --diff-filter=ACMR | grep '\.py$' || true)
JS_FILES=$(git diff --cached --name-only --diff-filter=ACMR | grep -E '\.(js|ts|tsx|jsx)$' || true)
RS_FILES=$(git diff --cached --name-only --diff-filter=ACMR | grep '\.rs$' || true)
GO_FILES=$(git diff --cached --name-only --diff-filter=ACMR | grep '\.go$' || true)

HAS_PY=false; [ -n "$PY_FILES" ] && HAS_PY=true
HAS_JS=false; [ -n "$JS_FILES" ] && HAS_JS=true
HAS_RS=false; [ -n "$RS_FILES" ] && HAS_RS=true
HAS_GO=false; [ -n "$GO_FILES" ] && HAS_GO=true

if ! $HAS_PY && ! $HAS_JS && ! $HAS_RS && ! $HAS_GO; then
    exit 0
fi

echo "══════════════════════════════════"
echo "  Pre-Commit Quality Gates"
echo "══════════════════════════════════"

FAILED=false

# ── Python 门禁 ──
if $HAS_PY; then
    echo ""
    echo "── Python Gates ──"

    # Gate 1: 语法检查
    echo -n "  syntax... "
    SYNTAX_OK=true
    for f in $PY_FILES; do
        [ -f "$f" ] || continue
        if ! python3 -m py_compile "$f" 2>/dev/null; then
            echo "✗ $f"
            SYNTAX_OK=false
            FAILED=true
            break
        fi
    done
    $SYNTAX_OK && echo "✓"

    # Gate 2: Lint (ruff)
    if command -v ruff &>/dev/null; then
        echo -n "  lint... "
        if ruff check $PY_FILES --select E,F,I,W --quiet 2>/dev/null; then
            echo "✓"
        else
            echo "✗ run: ruff check --fix"
            FAILED=true
        fi
    fi

    # Gate 3: 架构守卫（可选，改了核心模块时触发）
    # 自定义: 将 "src/core" 替换为你的核心模块路径
    CORE_PATTERN="src/core|src/engine"
    if echo "$PY_FILES" | grep -qE "$CORE_PATTERN"; then
        if [ -f "tests/unit/general/test_architecture.py" ]; then
            echo -n "  arch guards... "
            GUARD=$(python3 -m pytest tests/unit/general/test_architecture.py -q 2>&1 | tail -1)
            if echo "$GUARD" | grep -q "passed"; then
                echo "✓ ($GUARD)"
            else
                echo "✗ $GUARD"
                FAILED=true
            fi
        fi
    fi
fi

# ── JavaScript/TypeScript 门禁 ──
if $HAS_JS; then
    echo ""
    echo "── JS/TS Gates ──"

    # Gate 1: ESLint
    if command -v npx &>/dev/null && [ -f ".eslintrc.js" ] || [ -f ".eslintrc.json" ] || [ -f "eslint.config.js" ]; then
        echo -n "  eslint... "
        if npx eslint $JS_FILES --quiet 2>/dev/null; then
            echo "✓"
        else
            echo "✗ run: npx eslint --fix"
            FAILED=true
        fi
    fi

    # Gate 2: TypeScript 类型检查
    if [ -f "tsconfig.json" ] && command -v npx &>/dev/null; then
        echo -n "  tsc... "
        if npx tsc --noEmit --pretty false 2>/dev/null; then
            echo "✓"
        else
            echo "✗ type errors found"
            FAILED=true
        fi
    fi
fi

# ── Rust 门禁 ──
if $HAS_RS; then
    echo ""
    echo "── Rust Gates ──"

    CARGO=${CARGO:-cargo}

    echo -n "  build... "
    if $CARGO build --quiet 2>/dev/null; then
        echo "✓"
    else
        echo "✗ FAIL"
        FAILED=true
    fi

    echo -n "  clippy... "
    WARNINGS=$($CARGO clippy 2>&1 | grep "^warning\[" | wc -l | tr -d ' ')
    if [ "$WARNINGS" = "0" ]; then
        echo "✓"
    else
        echo "✗ $WARNINGS warnings"
        FAILED=true
    fi

    echo -n "  test... "
    if $CARGO test --quiet 2>/dev/null; then
        echo "✓"
    else
        echo "✗ FAIL"
        FAILED=true
    fi

    echo -n "  fmt... "
    if $CARGO fmt --check 2>/dev/null; then
        echo "✓"
    else
        echo "✗ run: cargo fmt"
        FAILED=true
    fi
fi

# ── Go 门禁 ──
if $HAS_GO; then
    echo ""
    echo "── Go Gates ──"

    echo -n "  build... "
    if go build ./... 2>/dev/null; then
        echo "✓"
    else
        echo "✗ FAIL"
        FAILED=true
    fi

    echo -n "  vet... "
    if go vet ./... 2>/dev/null; then
        echo "✓"
    else
        echo "✗ FAIL"
        FAILED=true
    fi

    echo -n "  test... "
    if go test ./... -short -count=1 2>/dev/null; then
        echo "✓"
    else
        echo "✗ FAIL"
        FAILED=true
    fi
fi

# ── PRD 自动统计更新 ──
if [ -f "scripts/update-prd-stats.py" ] && [ -f "docs/PRD.md" ]; then
    echo ""
    echo "── PRD Stats ──"
    python3 scripts/update-prd-stats.py
fi

echo ""
if $FAILED; then
    echo "══ BLOCKED: fix errors above ══"
    exit 1
else
    echo "══ ALL GATES PASSED ══"
    exit 0
fi
