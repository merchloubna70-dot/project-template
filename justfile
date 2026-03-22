# DevFlow — 任务驱动开发工作流
# 用法: just <command> [args]
# 注意: 不替代 Makefile，Makefile 保留用于构建/测试/Docker

set shell := ["bash", "-euo", "pipefail", "-c"]

PROJECT_DIR := justfile_directory()
DEVFLOW := PROJECT_DIR / "scripts/devflow.sh"

# ── 任务管理 ──

# 创建新任务: just task-new "Fix timeout bug"
task-new name:
    @bash {{DEVFLOW}} task-new "{{name}}"

# 列出所有任务
task-list:
    @bash {{DEVFLOW}} task-list

# 查看任务状态
task-status tid:
    @bash {{DEVFLOW}} status "{{tid}}"

# ── 工作流阶段 ──

# Plan: 创建 worktree + 分析任务
plan tid:
    #!/bin/bash
    set -euo pipefail
    bash {{DEVFLOW}} start "{{tid}}" 2>/dev/null || true
    WT=$(bash {{DEVFLOW}} worktree-enter "{{tid}}")
    echo "═══════════════════════════════════"
    echo "  PLAN: {{tid}}"
    echo "  Worktree: $WT"
    echo "═══════════════════════════════════"
    echo ""
    echo "Enter worktree to plan:"
    echo "  cd $WT"
    bash {{DEVFLOW}} log "{{tid}}" plan "plan started"

# Code: 进入 worktree 编码
code tid:
    #!/bin/bash
    set -euo pipefail
    WT=$(bash {{DEVFLOW}} worktree-enter "{{tid}}")
    echo "═══════════════════════════════════"
    echo "  CODE: {{tid}}"
    echo "  Worktree: $WT"
    echo "═══════════════════════════════════"
    echo ""
    echo "Enter worktree to code:"
    echo "  cd $WT"
    bash {{DEVFLOW}} log "{{tid}}" code "code started"

# Test: 在 worktree 中运行测试
test tid:
    #!/bin/bash
    set -euo pipefail
    WT=$(bash {{DEVFLOW}} worktree-enter "{{tid}}")
    echo "═══════════════════════════════════"
    echo "  TEST: {{tid}}"
    echo "  Worktree: $WT"
    echo "═══════════════════════════════════"
    cd "$WT"
    echo "Running unit tests..."
    make test-unit 2>&1
    TEST_RC=$?
    echo ""
    echo "Running arch tests..."
    make test-arch 2>&1
    ARCH_RC=$?
    echo ""
    if [ $TEST_RC -eq 0 ] && [ $ARCH_RC -eq 0 ]; then
        echo "TEST: PASS"
        bash {{DEVFLOW}} log "{{tid}}" test "PASS"
    else
        echo "TEST: FAIL"
        bash {{DEVFLOW}} log "{{tid}}" test "FAIL — unit=$TEST_RC arch=$ARCH_RC"
        exit 1
    fi

# Review: 审查变更
review tid:
    #!/bin/bash
    set -euo pipefail
    WT=$(bash {{DEVFLOW}} worktree-enter "{{tid}}")
    LOG="{{PROJECT_DIR}}/.devflow/logs/{{tid}}_review.md"
    echo "═══════════════════════════════════"
    echo "  REVIEW: {{tid}}"
    echo "  Worktree: $WT"
    echo "═══════════════════════════════════"
    cd "$WT"
    echo "" > "$LOG"
    echo "# Review: {{tid}}" >> "$LOG"
    echo "Date: $(date '+%Y-%m-%d %H:%M')" >> "$LOG"
    echo "" >> "$LOG"
    echo "## Changed Files" >> "$LOG"
    git diff main --stat >> "$LOG"
    echo "" >> "$LOG"
    echo "Review log: $LOG"
    echo "After review, write result:"
    echo "  echo 'RESULT: PASS' >> $LOG"
    bash {{DEVFLOW}} log "{{tid}}" review "review started"
    bash {{DEVFLOW}} move "{{tid}}" review

# Merge: 合并到 main
merge tid:
    #!/bin/bash
    set -euo pipefail
    echo "═══════════════════════════════════"
    echo "  MERGE: {{tid}}"
    echo "═══════════════════════════════════"
    bash {{DEVFLOW}} do-merge "{{tid}}"

# Clean: 清理 worktree
clean tid:
    @bash {{DEVFLOW}} worktree-clean "{{tid}}"

# ── 一键流程 ──

# Run: 引导全流程
run tid:
    #!/bin/bash
    set -euo pipefail
    echo "═══════════════════════════════════"
    echo "  RUN: {{tid}} (full workflow)"
    echo "═══════════════════════════════════"
    echo ""
    echo "DevFlow stages:"
    echo "  1. just plan {{tid}}"
    echo "  2. just code {{tid}}"
    echo "  3. just test {{tid}}"
    echo "  4. just review {{tid}}"
    echo "  5. just merge {{tid}}"
    echo "  6. just clean {{tid}}"
    echo ""
    echo "Starting plan..."
    just plan "{{tid}}"

# ── 帮助 ──
help:
    @echo "DevFlow commands:"
    @echo ""
    @echo "  Task management:"
    @echo "    just task-new \"description\"     Create new task"
    @echo "    just task-list                   List all tasks"
    @echo "    just task-status T-xxx           Show task status"
    @echo ""
    @echo "  Workflow stages:"
    @echo "    just plan T-xxx                  Plan (no code changes)"
    @echo "    just code T-xxx                  Code"
    @echo "    just test T-xxx                  Test"
    @echo "    just review T-xxx                Review"
    @echo "    just merge T-xxx                 Merge"
    @echo "    just clean T-xxx                 Clean"
    @echo ""
    @echo "  One-shot:"
    @echo "    just run T-xxx                   Full workflow"
