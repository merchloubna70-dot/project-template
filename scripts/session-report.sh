#!/bin/bash
# 会话启动健康快报 — 快速了解项目当前状态
# 可由 Claude Code SessionStart hook 自动调用
# 用法: bash scripts/session-report.sh

PROJECT_DIR=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
REPORT_DIR="$PROJECT_DIR/test-reports"
cd "$PROJECT_DIR"

echo "── Project Health Report ──"

# 项目名
PROJECT_NAME=$(basename "$PROJECT_DIR")
echo "Project: $PROJECT_NAME"

# Git 状态
BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "N/A")
LAST_COMMIT=$(git log -1 --format='%h %s' 2>/dev/null || echo "N/A")
TOTAL_COMMITS=$(git rev-list --count HEAD 2>/dev/null || echo "0")
DIRTY=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')
echo "Branch: $BRANCH ($TOTAL_COMMITS commits)"
echo "Last: $LAST_COMMIT"
[ "$DIRTY" -gt 0 ] && echo "Dirty: $DIRTY uncommitted files"

# Python 统计
PY_FILES=$(find . -name "*.py" -not -path "./.venv/*" -not -path "./.git/*" -not -path "*__pycache__*" -not -path "./node_modules/*" 2>/dev/null | wc -l | tr -d ' ')
PY_LINES=$(find . -name "*.py" -not -path "./.venv/*" -not -path "./.git/*" -not -path "*__pycache__*" -not -path "./node_modules/*" -exec cat {} + 2>/dev/null | wc -l | tr -d ' ')
TEST_FILES=$(find tests/ -name "test_*.py" 2>/dev/null | wc -l | tr -d ' ')
echo "Python: $PY_FILES files, $PY_LINES lines, $TEST_FILES test files"

# Rust 统计 (if applicable)
RUST_DIR=$(find . -name "Cargo.toml" -maxdepth 2 -not -path "./.git/*" -exec dirname {} \; | head -1)
if [ -n "$RUST_DIR" ] && [ -d "$RUST_DIR/src" ]; then
    RS_FILES=$(find "$RUST_DIR/src" -name "*.rs" 2>/dev/null | wc -l | tr -d ' ')
    RS_LINES=$(find "$RUST_DIR/src" -name "*.rs" -exec cat {} + 2>/dev/null | wc -l | tr -d ' ')
    RS_TESTS=$(grep -rc '#\[test\]' "$RUST_DIR/src/" --include='*.rs' 2>/dev/null | awk -F: '{s+=$2} END {print s+0}')
    echo "Rust: $RS_FILES files, $RS_LINES lines, $RS_TESTS tests"
fi

# JS/TS 统计 (if applicable)
JS_FILES=$(find . -name "*.ts" -o -name "*.tsx" -o -name "*.js" -o -name "*.jsx" 2>/dev/null | grep -v node_modules | grep -v ".git" | wc -l | tr -d ' ')
if [ "$JS_FILES" -gt 0 ]; then
    echo "JS/TS: $JS_FILES files"
fi

# Go 统计 (if applicable)
GO_FILES=$(find . -name "*.go" -not -path "./.git/*" 2>/dev/null | wc -l | tr -d ' ')
if [ "$GO_FILES" -gt 0 ]; then
    GO_LINES=$(find . -name "*.go" -not -path "./.git/*" -exec cat {} + 2>/dev/null | wc -l | tr -d ' ')
    echo "Go: $GO_FILES files, $GO_LINES lines"
fi

# 技术债
TODO_PY=$(grep -rc "TODO\|FIXME\|HACK\|XXX" --include="*.py" . 2>/dev/null | awk -F: '{s+=$2} END {print s+0}')
[ "$TODO_PY" -gt 0 ] && echo "Debt: $TODO_PY TODO/FIXME markers"

# 覆盖率 (if baseline exists)
[ -f "$REPORT_DIR/coverage-baseline.txt" ] && echo "Coverage: $(cat $REPORT_DIR/coverage-baseline.txt)%"

# 编译时间趋势 (Rust)
if [ -f "$REPORT_DIR/build-time.csv" ]; then
    AVG=$(tail -5 "$REPORT_DIR/build-time.csv" | awk -F, '{s+=$2; n++} END {if(n>0) printf "%.0f", s/n; else print "?"}')
    echo "Build avg: ${AVG}s (last 5)"
fi

# API 追踪
[ -f "$REPORT_DIR/api-baseline.txt" ] && echo "API: $(wc -l < $REPORT_DIR/api-baseline.txt | tr -d ' ') pub items"

echo "── End Report ──"
