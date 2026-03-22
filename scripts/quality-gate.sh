#!/bin/bash
# 质量门禁 — 全面质量检查（手动或 CI 触发）
# 用法: ./scripts/quality-gate.sh [模块名]
# 环境变量:
#   SKIP_COVERAGE=1   跳过覆盖率检查
#   COV_THRESHOLD=70  覆盖率阈值（默认 70）

set -euo pipefail

PROJECT_DIR=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cd "$PROJECT_DIR"

REPORT_DIR="$PROJECT_DIR/test-reports"
mkdir -p "$REPORT_DIR"

MODULE=${1:-""}
COV_THRESHOLD=${COV_THRESHOLD:-70}
PASS=0
FAIL=0
SKIP=0

result() {
    if [ "$1" = "PASS" ]; then ((PASS++)); echo "  $2: PASS $3"
    elif [ "$1" = "FAIL" ]; then ((FAIL++)); echo "  $2: FAIL $3"
    else ((SKIP++)); echo "  $2: SKIP $3"
    fi
}

echo ""
echo "══════════════════════════════════════"
echo "  Quality Gate"
echo "══════════════════════════════════════"
echo "  Module: ${MODULE:-all}"
echo "  Time:   $(date '+%H:%M:%S')"
echo "──────────────────────────────────────"

# ── Python Gates ──
HAS_PYTHON=$(find . -name "*.py" -not -path "./.venv/*" -not -path "./.git/*" | head -1)

if [ -n "$HAS_PYTHON" ]; then
    # Gate 1: 语法检查
    SYNTAX_ERRORS=$(find . -name "*.py" -not -path "./.venv/*" -not -path "./.git/*" -not -path "./node_modules/*" -print0 | xargs -0 -n1 python3 -m py_compile 2>&1 | grep -c "Error" || echo "0")
    if [ "$SYNTAX_ERRORS" = "0" ]; then
        result "PASS" "Syntax   " ""
    else
        result "FAIL" "Syntax   " "($SYNTAX_ERRORS errors)"
    fi

    # Gate 2: Lint
    if command -v ruff &>/dev/null; then
        LINT_OUT=$(ruff check . --select E,F,I,W,UP --quiet 2>&1 || true)
        if [ -z "$LINT_OUT" ]; then
            result "PASS" "Lint     " ""
        else
            LINT_COUNT=$(echo "$LINT_OUT" | wc -l | tr -d ' ')
            result "FAIL" "Lint     " "($LINT_COUNT issues)"
        fi
    else
        result "SKIP" "Lint     " "(ruff not installed)"
    fi

    # Gate 3: Unit Tests
    if [ -d "tests/unit" ]; then
        TEST_OUT=$(python3 -m pytest tests/unit/ -q 2>&1 || true)
        TEST_RESULT=$(echo "$TEST_OUT" | tail -1)
        if echo "$TEST_RESULT" | grep -q "passed"; then
            result "PASS" "Unit Test" "($TEST_RESULT)"
        else
            result "FAIL" "Unit Test" "($TEST_RESULT)"
        fi
    else
        result "SKIP" "Unit Test" "(no tests/unit/)"
    fi

    # Gate 4: Architecture Guards
    if [ -d "tests/unit/general" ]; then
        ARCH_OUT=$(python3 -m pytest tests/unit/general/ -q 2>&1 || true)
        ARCH_RESULT=$(echo "$ARCH_OUT" | tail -1)
        if echo "$ARCH_RESULT" | grep -q "passed"; then
            result "PASS" "Arch     " "($ARCH_RESULT)"
        else
            result "FAIL" "Arch     " "($ARCH_RESULT)"
        fi
    else
        result "SKIP" "Arch     " "(no tests/unit/general/)"
    fi

    # Gate 5: Integration Tests
    if [ -d "tests/integration" ]; then
        INT_OUT=$(python3 -m pytest tests/integration/ -q 2>&1 || true)
        INT_RESULT=$(echo "$INT_OUT" | tail -1)
        if echo "$INT_RESULT" | grep -q "passed"; then
            result "PASS" "Integrat " "($INT_RESULT)"
        else
            result "FAIL" "Integrat " "($INT_RESULT)"
        fi
    else
        result "SKIP" "Integrat " "(no tests/integration/)"
    fi

    # Gate 6: Coverage
    if [ "${SKIP_COVERAGE:-0}" != "1" ]; then
        COV_OUT=$(python3 -m pytest tests/ --cov=src --cov-report=term-missing --quiet 2>&1 || true)
        COV_PCT=$(echo "$COV_OUT" | grep "TOTAL" | awk '{print $NF}' | tr -d '%')
        if [ -n "$COV_PCT" ]; then
            IS_PASS=$(awk "BEGIN {print ($COV_PCT >= $COV_THRESHOLD) ? 1 : 0}")
            if [ "$IS_PASS" -eq 1 ]; then
                result "PASS" "Coverage " "(${COV_PCT}% >= ${COV_THRESHOLD}%)"
            else
                result "FAIL" "Coverage " "(${COV_PCT}% < ${COV_THRESHOLD}%)"
            fi
            echo "$COV_PCT" > "$REPORT_DIR/coverage-baseline.txt"
        else
            result "SKIP" "Coverage " "(pytest-cov not available)"
        fi
    else
        result "SKIP" "Coverage " "(SKIP_COVERAGE=1)"
    fi

    # Gate 7: 技术债扫描
    TODO_COUNT=$(grep -rc "TODO\|FIXME\|HACK\|XXX" --include="*.py" . 2>/dev/null | awk -F: '{s+=$2} END {print s+0}')
    DEBT_NOW="todo=$TODO_COUNT"
    if [ -f "$REPORT_DIR/debt-baseline.txt" ]; then
        OLD_TODO=$(sed -n 's/.*todo=\([0-9]*\).*/\1/p' "$REPORT_DIR/debt-baseline.txt" | head -1)
        OLD_TODO=${OLD_TODO:-0}
        if [ "$TODO_COUNT" -gt "$OLD_TODO" ]; then
            result "FAIL" "Debt     " "(todo: $OLD_TODO → $TODO_COUNT, +$((TODO_COUNT - OLD_TODO)))"
        else
            result "PASS" "Debt     " "($DEBT_NOW)"
        fi
    else
        result "PASS" "Debt     " "(baseline: $DEBT_NOW)"
    fi
    echo "$DEBT_NOW" > "$REPORT_DIR/debt-baseline.txt"
fi

# ── Rust Gates (if applicable) ──
CARGO=${CARGO:-cargo}
RUST_DIR=$(find . -name "Cargo.toml" -maxdepth 2 -not -path "./.git/*" -exec dirname {} \; | head -1)

if [ -n "$RUST_DIR" ] && [ -d "$RUST_DIR" ]; then
    cd "$RUST_DIR"

    echo ""
    echo "── Rust ──"

    # Build
    BUILD_START=$(date +%s)
    if $CARGO build --quiet 2>/dev/null; then
        BUILD_SECS=$(( $(date +%s) - BUILD_START ))
        result "PASS" "R-Build  " "(${BUILD_SECS}s)"
    else
        result "FAIL" "R-Build  " ""
    fi

    # Clippy
    CLIPPY_OUT=$($CARGO clippy -- -D warnings 2>&1 || true)
    if echo "$CLIPPY_OUT" | grep -q "^error"; then
        result "FAIL" "R-Clippy " ""
    else
        result "PASS" "R-Clippy " ""
    fi

    # Test
    TEST_OUT=$($CARGO test 2>&1 || true)
    PASSED_T=$(echo "$TEST_OUT" | grep "test result" | grep -oE "[0-9]+ passed" | head -1 || echo "0 passed")
    if echo "$TEST_OUT" | grep -q "test result: ok"; then
        result "PASS" "R-Test   " "($PASSED_T)"
    else
        result "FAIL" "R-Test   " ""
    fi

    # Format
    if $CARGO fmt --check 2>/dev/null; then
        result "PASS" "R-Fmt    " ""
    else
        result "FAIL" "R-Fmt    " ""
    fi

    # API 签名
    CURRENT_API=$(grep -rn "pub fn\|pub async fn\|pub struct\|pub enum\|pub trait\|pub type" src/ --include="*.rs" 2>/dev/null | sort)
    if [ -f "$REPORT_DIR/api-baseline.txt" ]; then
        REMOVED=$(diff <(cat "$REPORT_DIR/api-baseline.txt") <(echo "$CURRENT_API") | grep "^< " | wc -l | tr -d ' ')
        if [ "$REMOVED" -gt 0 ]; then
            result "FAIL" "R-API    " "($REMOVED pub items removed)"
        else
            result "PASS" "R-API    " ""
        fi
    else
        result "PASS" "R-API    " "(baseline created)"
    fi
    echo "$CURRENT_API" > "$REPORT_DIR/api-baseline.txt"

    cd "$PROJECT_DIR"
fi

# ── Summary ──
echo ""
echo "──────────────────────────────────────"
TOTAL=$((PASS + FAIL + SKIP))
echo "  Total: $PASS pass, $FAIL fail, $SKIP skip / $TOTAL gates"

if [ "$FAIL" -gt 0 ]; then
    echo ""
    echo "  VERDICT: FAIL"
    echo "══════════════════════════════════════"
    exit 1
else
    echo ""
    echo "  VERDICT: ALL GATES PASSED"
    echo "══════════════════════════════════════"
    exit 0
fi
