#!/bin/bash
# 覆盖率趋势追踪 — 记录每次覆盖率并与上次对比
# 用法: ./scripts/coverage-trend.sh [模块名]

PROJECT_DIR=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
REPORT_DIR="$PROJECT_DIR/test-reports"
TREND_FILE="$REPORT_DIR/coverage-trend.csv"

cd "$PROJECT_DIR"
mkdir -p "$REPORT_DIR"

# 初始化趋势文件
if [ ! -f "$TREND_FILE" ]; then
    echo "timestamp,coverage_pct,tests_passed,tests_failed,module" > "$TREND_FILE"
fi

MODULE=${1:-"all"}

# Python 覆盖率
COV_OUT=$(python3 -m pytest tests/ --cov=src --cov-report=term-missing --quiet 2>&1 || true)
COV_PCT=$(echo "$COV_OUT" | grep "TOTAL" | awk '{print $NF}' | tr -d '%')

if [ -z "$COV_PCT" ]; then
    echo "Coverage tool not available. Install: pip install pytest-cov"
    exit 1
fi

# 测试 pass/fail 数
PASSED=$(echo "$COV_OUT" | grep -oE "[0-9]+ passed" | head -1 | grep -oE "[0-9]+" || echo "0")
FAILED=$(echo "$COV_OUT" | grep -oE "[0-9]+ failed" | head -1 | grep -oE "[0-9]+" || echo "0")

# 读取上次覆盖率
LAST_COV=$(tail -1 "$TREND_FILE" 2>/dev/null | cut -d',' -f2)

# 记录本次
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
echo "$TIMESTAMP,$COV_PCT,$PASSED,$FAILED,$MODULE" >> "$TREND_FILE"

# 输出对比
echo "══════════════════════════════════════"
echo "  Coverage Trend"
echo "══════════════════════════════════════"
echo "  Module:   $MODULE"
echo "  Current:  ${COV_PCT}%"

if [ -n "$LAST_COV" ] && [ "$LAST_COV" != "coverage_pct" ]; then
    DIFF=$(echo "$COV_PCT - $LAST_COV" | bc -l 2>/dev/null || echo "?")
    if echo "$DIFF" | grep -q "^-"; then
        echo "  Previous: ${LAST_COV}%"
        echo "  Delta:    ${DIFF}% *** REGRESSION ***"
    elif [ "$DIFF" = "0" ] || [ "$DIFF" = ".0" ]; then
        echo "  Previous: ${LAST_COV}%"
        echo "  Delta:    unchanged"
    else
        echo "  Previous: ${LAST_COV}%"
        echo "  Delta:    +${DIFF}%"
    fi
fi

echo "  Tests:    $PASSED passed, $FAILED failed"
echo "──────────────────────────────────────"

# 最近 5 次趋势
echo "  Recent:"
tail -5 "$TREND_FILE" | while IFS=',' read -r ts cov p f m; do
    [ "$ts" = "timestamp" ] && continue
    echo "    $ts  ${cov}%  ${p}p/${f}f  [$m]"
done
echo "══════════════════════════════════════"

# 覆盖率下降时警告
if [ -n "$LAST_COV" ] && [ "$LAST_COV" != "coverage_pct" ]; then
    if echo "$COV_PCT < $LAST_COV" | bc -l 2>/dev/null | grep -q "^1"; then
        echo ""
        echo "WARNING: Coverage decreased from ${LAST_COV}% to ${COV_PCT}%"
        exit 1
    fi
fi
