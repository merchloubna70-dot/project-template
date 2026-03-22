#!/bin/bash
# DevFlow — 轻量任务驱动开发工作流
# 任务管理 + worktree 隔离 + 阶段流转
# 用法: devflow.sh <command> [args...]

set -euo pipefail

PROJECT_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
TASKS_DIR="$PROJECT_ROOT/.devflow/tasks"
LOGS_DIR="$PROJECT_ROOT/.devflow/logs"
WORKTREES_DIR="$PROJECT_ROOT/.worktrees"

mkdir -p "$TASKS_DIR"/{todo,doing,review,done} "$LOGS_DIR"

# ── 颜色 ──
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info()  { echo -e "${BLUE}[devflow]${NC} $*"; }
ok()    { echo -e "${GREEN}[devflow]${NC} $*"; }
warn()  { echo -e "${YELLOW}[devflow]${NC} $*"; }
err()   { echo -e "${RED}[devflow]${NC} $*" >&2; }

# ── 生成 Task ID ──
generate_task_id() {
    local date_part
    date_part=$(date +%Y%m%d)
    local seq=1
    while true; do
        local tid
        tid=$(printf "T-%s-%03d" "$date_part" "$seq")
        local found=false
        for dir in todo doing review done; do
            [ -f "$TASKS_DIR/$dir/$tid.md" ] && found=true
        done
        if ! $found; then
            echo "$tid"
            return
        fi
        seq=$((seq + 1))
    done
}

# ── 查找任务文件 ──
find_task() {
    local tid="$1"
    for dir in todo doing review done; do
        local f="$TASKS_DIR/$dir/$tid.md"
        if [ -f "$f" ]; then
            echo "$f"
            return
        fi
    done
    return 1
}

# ── 获取任务状态 ──
task_status() {
    local tid="$1"
    for dir in todo doing review done; do
        if [ -f "$TASKS_DIR/$dir/$tid.md" ]; then
            echo "$dir"
            return
        fi
    done
    echo "not_found"
}

# ── 移动任务到新状态 ──
move_task() {
    local tid="$1"
    local target="$2"
    local src
    src=$(find_task "$tid") || { err "Task $tid not found"; return 1; }
    local dest="$TASKS_DIR/$target/$tid.md"
    mv "$src" "$dest"
    sed -i '' "s/^Status: .*/Status: $target/" "$dest" 2>/dev/null || \
    sed -i "s/^Status: .*/Status: $target/" "$dest"
    ok "Task $tid → $target"
}

# ── CMD: task-new ──
cmd_task_new() {
    local name="${1:?Usage: devflow.sh task-new <description>}"
    local tid
    tid=$(generate_task_id)
    local task_file="$TASKS_DIR/todo/$tid.md"
    local created
    created=$(date '+%Y-%m-%d %H:%M')

    cat > "$task_file" << EOF
---
id: $tid
created: $created
---

# $tid: $name

**Goal:** $name

**Scope:**
- (to be filled)

**Constraints:**
- Minimal changes, no behavior changes
- No unrelated refactoring
- No scope creep

**Acceptance:**
- [ ] Tests pass (test-unit + test-arch)
- [ ] Review PASS
- [ ] Merged to main

**Status:** todo
**Branch:** task/$tid
**Worktree:** $WORKTREES_DIR/$tid
EOF

    ok "Created: $tid"
    echo "  File: $task_file"
    echo "  Name: $name"
    echo "$tid"
}

# ── CMD: task-list ──
cmd_task_list() {
    echo "═══════════════════════════════════"
    echo "  DevFlow — Task List"
    echo "═══════════════════════════════════"
    for dir in todo doing review done; do
        local count
        count=$(find "$TASKS_DIR/$dir" -name "T-*.md" 2>/dev/null | wc -l | tr -d ' ')
        if [ "$count" -gt 0 ]; then
            echo ""
            echo "[$dir] ($count)"
            for f in "$TASKS_DIR/$dir"/T-*.md; do
                local tid
                tid=$(basename "$f" .md)
                local title
                title=$(grep "^# " "$f" | head -1 | sed 's/^# //')
                echo "  $tid  $title"
            done
        fi
    done
    echo ""
}

# ── CMD: worktree-create ──
cmd_worktree_create() {
    local tid="${1:?Usage: devflow.sh worktree-create <TASK_ID>}"
    local wt_dir="$WORKTREES_DIR/$tid"
    local branch="task/$tid"

    if [ -d "$wt_dir" ]; then
        warn "Worktree exists: $wt_dir"
        return 0
    fi

    mkdir -p "$WORKTREES_DIR"
    cd "$PROJECT_ROOT"

    git worktree add -b "$branch" "$wt_dir" main 2>/dev/null || \
    git worktree add "$wt_dir" "$branch" 2>/dev/null || \
    { err "Cannot create worktree: $wt_dir"; return 1; }

    ok "Worktree created: $wt_dir (branch: $branch)"
    echo "$wt_dir"
}

# ── CMD: worktree-enter ──
cmd_worktree_enter() {
    local tid="${1:?Usage: devflow.sh worktree-enter <TASK_ID>}"
    local wt_dir="$WORKTREES_DIR/$tid"

    if [ ! -d "$wt_dir" ]; then
        err "Worktree not found: $wt_dir — run worktree-create first"
        return 1
    fi

    echo "$wt_dir"
}

# ── CMD: worktree-clean ──
cmd_worktree_clean() {
    local tid="${1:?Usage: devflow.sh worktree-clean <TASK_ID>}"
    local wt_dir="$WORKTREES_DIR/$tid"
    local branch="task/$tid"

    if [ -d "$wt_dir" ]; then
        cd "$PROJECT_ROOT"
        git worktree remove "$wt_dir" --force 2>/dev/null || true
        ok "Worktree removed: $wt_dir"
    fi

    local status
    status=$(task_status "$tid")
    if [ "$status" = "done" ] || [ "${2:-}" = "--force" ]; then
        git branch -D "$branch" 2>/dev/null && ok "Branch deleted: $branch" || true
    else
        info "Branch kept: $branch (status: $status, add --force to delete)"
    fi
}

# ── CMD: start ──
cmd_start() {
    local tid="${1:?Usage: devflow.sh start <TASK_ID>}"
    cmd_worktree_create "$tid"
    move_task "$tid" "doing"
}

# ── CMD: do-merge ──
cmd_do_merge() {
    local tid="${1:?Usage: devflow.sh do-merge <TASK_ID>}"
    local branch="task/$tid"

    cd "$PROJECT_ROOT"
    git checkout main
    git merge --no-ff "$branch" -m "merge: $tid — $(head -3 "$(find_task "$tid")" | grep "^# " | sed 's/^# [^ ]* //')"

    move_task "$tid" "done"
    ok "Merged: $branch → main"
}

# ── CMD: log ──
cmd_log() {
    local tid="${1:?Usage: devflow.sh log <TASK_ID> <phase> <content>}"
    local phase="${2:?Missing phase}"
    shift 2
    local content="$*"
    local log_file="$LOGS_DIR/${tid}_${phase}.md"
    local ts
    ts=$(date '+%Y-%m-%d %H:%M:%S')

    echo "[$ts] $content" >> "$log_file"
}

# ── CMD: status ──
cmd_status() {
    local tid="${1:?Usage: devflow.sh status <TASK_ID>}"
    local status
    status=$(task_status "$tid")
    local wt_dir="$WORKTREES_DIR/$tid"

    echo "═══════════════════════════════════"
    echo "  Task: $tid"
    echo "  Status: $status"
    echo "  Worktree: $([ -d "$wt_dir" ] && echo "✓ $wt_dir" || echo "✗ not found")"
    echo "  Branch: task/$tid"
    echo "═══════════════════════════════════"

    local task_file
    if task_file=$(find_task "$tid"); then
        echo ""
        cat "$task_file"
    fi
}

# ── 主路由 ──
cmd="${1:-help}"
shift || true

case "$cmd" in
    task-new)        cmd_task_new "$@" ;;
    task-list)       cmd_task_list ;;
    start)           cmd_start "$@" ;;
    worktree-create) cmd_worktree_create "$@" ;;
    worktree-enter)  cmd_worktree_enter "$@" ;;
    worktree-clean)  cmd_worktree_clean "$@" ;;
    do-merge)        cmd_do_merge "$@" ;;
    log)             cmd_log "$@" ;;
    status)          cmd_status "$@" ;;
    move)            move_task "$@" ;;
    help)
        echo "DevFlow commands:"
        echo "  task-new <desc>        Create task"
        echo "  task-list              List all tasks"
        echo "  start <TASK_ID>        Start task (create worktree + set doing)"
        echo "  status <TASK_ID>       Show task status"
        echo "  worktree-create <ID>   Create worktree"
        echo "  worktree-enter <ID>    Get worktree path"
        echo "  worktree-clean <ID>    Clean worktree"
        echo "  do-merge <ID>          Merge to main"
        echo "  log <ID> <phase> <msg> Log event"
        echo "  move <ID> <status>     Move task status"
        ;;
    *)
        err "Unknown command: $cmd"
        exit 1
        ;;
esac
