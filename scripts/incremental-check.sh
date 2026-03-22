#!/bin/bash
# 增量检查 — 文件保存时自动触发
# 根据改动文件类型，执行对应的快速检查
# 用法: incremental-check.sh [changed_file_path]
# 可通过 Claude Code hook 或 IDE 文件保存事件触发

CHANGED_FILE=${1:-""}
PROJECT_DIR=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
REPORT_DIR="$PROJECT_DIR/test-reports"

cd "$PROJECT_DIR"
mkdir -p "$REPORT_DIR"

# ── 检测文件类型 ──
case "$CHANGED_FILE" in
    *.py)   MODE="python" ;;
    *.rs)   MODE="rust" ;;
    *.go)   MODE="go" ;;
    *.js|*.ts|*.tsx|*.jsx) MODE="js" ;;
    *Cargo.toml) MODE="cargo" ;;
    *package.json) MODE="npm" ;;
    *)      MODE="unknown" ;;
esac

echo "──────────────────────────────────"
echo "  Incremental Check"
echo "  File: $(basename "$CHANGED_FILE")"
echo "  Mode: $MODE"
echo "──────────────────────────────────"

# ── Python ──
if [ "$MODE" = "python" ]; then
    CHANGED_BASE=$(basename "$CHANGED_FILE" .py)

    # Gate 1: 语法检查
    echo -n "  syntax... "
    if python3 -m py_compile "$CHANGED_FILE" 2>/dev/null; then
        echo "✓"
    else
        echo "✗ FAIL"
        exit 1
    fi

    # Gate 2: 对应测试
    echo -n "  tests... "
    RELATED_TEST=$(find tests/unit -name "test_${CHANGED_BASE}.py" -type f 2>/dev/null | head -1)
    if [ -n "$RELATED_TEST" ]; then
        RESULT=$(python3 -m pytest "$RELATED_TEST" -q 2>&1 | tail -1)
        if echo "$RESULT" | grep -q "passed"; then
            echo "✓ ($RESULT)"
        else
            echo "✗ $RESULT"
            exit 1
        fi
    else
        echo "- (no matching test)"
    fi

    # Gate 3: 架构守卫（改了核心模块时）
    # 自定义: 将 CORE_PATTERN 替换为你的核心模块路径
    CORE_PATTERN="src/core|src/engine|src/domain"
    if echo "$CHANGED_FILE" | grep -qE "$CORE_PATTERN"; then
        if [ -f "tests/unit/general/test_architecture.py" ]; then
            echo -n "  arch guards... "
            GUARD=$(python3 -m pytest tests/unit/general/test_architecture.py -q 2>&1 | tail -1)
            if echo "$GUARD" | grep -q "passed"; then
                echo "✓ ($GUARD)"
            else
                echo "⚠ $GUARD"
            fi
        fi
    fi

    # Gate 4: import 检查
    echo -n "  import... "
    MODULE_PATH=$(echo "$CHANGED_FILE" | sed "s|/|.|g" | sed "s|\.py$||")
    if python3 -c "import importlib; importlib.import_module('$MODULE_PATH')" 2>/dev/null; then
        echo "✓"
    else
        echo "- (skip)"
    fi

    exit 0
fi

# ── Rust ──
if [ "$MODE" = "rust" ] || [ "$MODE" = "cargo" ]; then
    CARGO=${CARGO:-cargo}
    RUST_DIR=$(find . -name "Cargo.toml" -maxdepth 2 -exec dirname {} \; | head -1)
    [ -z "$RUST_DIR" ] && { echo "  No Rust project found"; exit 0; }
    cd "$RUST_DIR"

    # Gate 1: Build
    BUILD_START=$(date +%s)
    echo -n "  build... "
    if $CARGO build --quiet 2>/dev/null; then
        BUILD_SECS=$(( $(date +%s) - BUILD_START ))
        echo "✓ (${BUILD_SECS}s)"
        echo "$(date '+%Y-%m-%d %H:%M:%S'),$BUILD_SECS" >> "$REPORT_DIR/build-time.csv"
    else
        echo "✗ FAIL"
        exit 1
    fi

    # Gate 2: Clippy
    echo -n "  clippy... "
    CLIPPY_OUT=$($CARGO clippy -- -D warnings 2>&1 || true)
    if echo "$CLIPPY_OUT" | grep -q "^error"; then
        echo "✗ FAIL"
        echo "$CLIPPY_OUT" | grep "^error" | head -3
        exit 1
    fi
    echo "✓"

    # Gate 3: Test
    echo -n "  test... "
    if [ "$MODE" = "rust" ]; then
        MODULE=$(echo "$CHANGED_FILE" | sed 's|.*/src/||' | cut -d'/' -f1)
        TEST_OUT=$($CARGO test "$MODULE" 2>&1 || true)
    else
        TEST_OUT=$($CARGO test 2>&1 || true)
    fi
    PASSED=$(echo "$TEST_OUT" | grep "test result" | grep -oE "[0-9]+ passed" | head -1 || echo "0 passed")
    if echo "$TEST_OUT" | grep -q "test result: ok"; then
        echo "✓ ($PASSED)"
    else
        echo "✗ FAIL"
        exit 1
    fi

    # Gate 4: Format
    echo -n "  fmt... "
    if $CARGO fmt --check 2>/dev/null; then
        echo "✓"
    else
        echo "⚠ run: cargo fmt"
    fi

    # Gate 5: API 签名变更
    CURRENT_API=$(grep -rn "pub fn\|pub async fn\|pub struct\|pub enum\|pub trait\|pub type" src/ --include="*.rs" 2>/dev/null | sort)
    if [ -f "$REPORT_DIR/api-baseline.txt" ]; then
        REMOVED=$(diff <(cat "$REPORT_DIR/api-baseline.txt") <(echo "$CURRENT_API") | grep "^< " | wc -l | tr -d ' ')
        ADDED=$(diff <(cat "$REPORT_DIR/api-baseline.txt") <(echo "$CURRENT_API") | grep "^> " | wc -l | tr -d ' ')
        if [ "$REMOVED" -gt 0 ]; then
            echo "  api: WARNING — $REMOVED pub items removed, $ADDED added"
        elif [ "$ADDED" -gt 0 ]; then
            echo "  api: ok (+$ADDED new)"
        fi
        echo "$CURRENT_API" > "$REPORT_DIR/api-baseline.txt"
    else
        echo "$CURRENT_API" > "$REPORT_DIR/api-baseline.txt"
        echo "  api: baseline created"
    fi

    # Gate 6: 技术债
    UNWRAP_NOW=$(grep -rc "\.unwrap()" src/ --include="*.rs" 2>/dev/null | awk -F: '{s+=$2} END {print s+0}')
    TODO_NOW=$(grep -rc "todo!\|unimplemented!\|FIXME" src/ --include="*.rs" 2>/dev/null | awk -F: '{s+=$2} END {print s+0}')
    UNSAFE_NOW=$(grep -rc "unsafe " src/ --include="*.rs" 2>/dev/null | awk -F: '{s+=$2} END {print s+0}')
    DEBT_NOW="unwrap=$UNWRAP_NOW todo=$TODO_NOW unsafe=$UNSAFE_NOW"
    if [ -f "$REPORT_DIR/debt-baseline.txt" ]; then
        echo "  debt: $DEBT_NOW"
    else
        echo "$DEBT_NOW" > "$REPORT_DIR/debt-baseline.txt"
        echo "  debt: baseline ($DEBT_NOW)"
    fi

    exit 0
fi

# ── JavaScript/TypeScript ──
if [ "$MODE" = "js" ]; then
    # Gate 1: Lint
    if command -v npx &>/dev/null; then
        echo -n "  lint... "
        if npx eslint "$CHANGED_FILE" --quiet 2>/dev/null; then
            echo "✓"
        else
            echo "⚠ lint issues"
        fi
    fi

    # Gate 2: Type check
    if [ -f "tsconfig.json" ]; then
        echo -n "  tsc... "
        if npx tsc --noEmit --pretty false 2>/dev/null; then
            echo "✓"
        else
            echo "⚠ type errors"
        fi
    fi

    # Gate 3: Related test
    CHANGED_BASE=$(basename "$CHANGED_FILE" | sed 's/\.[^.]*$//')
    RELATED_TEST=$(find tests/ src/ -name "${CHANGED_BASE}.test.*" -o -name "${CHANGED_BASE}.spec.*" 2>/dev/null | head -1)
    if [ -n "$RELATED_TEST" ]; then
        echo -n "  test... "
        npx jest "$RELATED_TEST" --silent 2>/dev/null && echo "✓" || echo "⚠"
    fi

    exit 0
fi

# ── Go ──
if [ "$MODE" = "go" ]; then
    PKG_DIR=$(dirname "$CHANGED_FILE")

    echo -n "  build... "
    go build "./$PKG_DIR/..." 2>/dev/null && echo "✓" || { echo "✗ FAIL"; exit 1; }

    echo -n "  vet... "
    go vet "./$PKG_DIR/..." 2>/dev/null && echo "✓" || echo "⚠"

    echo -n "  test... "
    go test "./$PKG_DIR/..." -short -count=1 2>/dev/null && echo "✓" || echo "⚠"

    exit 0
fi

echo "  Skip (unknown file type)"
exit 0
