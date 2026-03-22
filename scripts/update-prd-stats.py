#!/usr/bin/env python3
"""PRD 自动统计更新 — 每次 pre-commit 自动执行。

扫描代码库，更新 docs/PRD.md 末尾的实时统计表。
移植自 CineOS update-prd-stats.py。

自定义指南:
  1. 修改 SCAN_CONFIG 定义你的项目扫描规则
  2. 修改 build_stats() 自定义输出格式
"""

import os
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parent.parent
PRD_PATH = PROJECT_DIR / "docs" / "PRD.md"

STATS_MARKER_START = "<!-- AUTOSTATS:START -->"
STATS_MARKER_END = "<!-- AUTOSTATS:END -->"

# ── 自定义扫描规则 ──
# 格式: { "显示名": "glob 模式" }
SCAN_CONFIG = {
    "Source files (.py)": "src/**/*.py",
    "Test files": "tests/**/*.py",
    "Config files": "*.toml",
}

# 排除模式（不计入统计）
EXCLUDE_PATTERNS = ["**/__pycache__/**", "**/.venv/**", "**/node_modules/**"]


def count_files(pattern: str, base: Path = PROJECT_DIR) -> int:
    matches = list(base.glob(pattern))
    for exc in EXCLUDE_PATTERNS:
        exc_matches = set(base.glob(exc))
        matches = [m for m in matches if m not in exc_matches]
    return len(matches)


def count_lines(pattern: str, base: Path = PROJECT_DIR) -> int:
    total = 0
    for f in base.glob(pattern):
        if any(f.match(exc) for exc in EXCLUDE_PATTERNS):
            continue
        try:
            total += sum(1 for _ in open(f, "r", errors="ignore"))
        except (OSError, UnicodeDecodeError):
            pass
    return total


def run(cmd: str, cwd: str = str(PROJECT_DIR)) -> str:
    try:
        r = subprocess.run(
            cmd, shell=True, capture_output=True, text=True, cwd=cwd, timeout=60
        )
        return r.stdout.strip()
    except Exception:
        return ""


def count_tests() -> int:
    """尝试收集 pytest 测试数。"""
    out = run("python3 -m pytest --co -q 2>/dev/null | tail -1")
    m = re.search(r"(\d+) tests?", out)
    return int(m.group(1)) if m else 0


def get_git_info() -> dict:
    return {
        "last_commit": run("git log -1 --format='%h %s'"),
        "branch": run("git rev-parse --abbrev-ref HEAD"),
        "commit_count": run("git rev-list --count HEAD"),
    }


def build_stats() -> str:
    """构建统计表 markdown。"""
    git = get_git_info()
    now = datetime.now().strftime("%Y-%m-%d %H:%M")

    # 文件统计
    file_rows = ""
    for label, pattern in SCAN_CONFIG.items():
        count = count_files(pattern)
        file_rows += f"| {label} | {count} |\n"

    # 测试统计
    test_collected = count_tests()

    # 代码行数（扫描所有 src 下的源码）
    py_loc = count_lines("src/**/*.py")
    js_loc = count_lines("src/**/*.{js,ts,tsx,jsx}")
    rs_loc = count_lines("src/**/*.rs")
    go_loc = count_lines("**/*.go")
    total_loc = py_loc + js_loc + rs_loc + go_loc

    return f"""{STATS_MARKER_START}

---

## Appendix: Live Statistics (Auto-Updated)

> Generated at `{now}` | commit `{git['last_commit']}` | branch `{git['branch']}`

### Codebase Metrics

| Metric | Value |
|--------|-------|
{file_rows}| Tests collected | {test_collected} |
| Lines of code | {total_loc:,} |
| Total commits | {git['commit_count']} |

{STATS_MARKER_END}"""


def update_prd():
    """更新 PRD.md 中的自动统计区块。"""
    if not PRD_PATH.exists():
        print("  prd stats... skip (docs/PRD.md not found)")
        return False

    content = PRD_PATH.read_text()
    stats = build_stats()

    if STATS_MARKER_START in content:
        pattern = re.escape(STATS_MARKER_START) + r".*?" + re.escape(STATS_MARKER_END)
        new_content = re.sub(pattern, stats, content, flags=re.DOTALL)
    else:
        new_content = content.rstrip() + "\n\n" + stats + "\n"

    if new_content != content:
        PRD_PATH.write_text(new_content)
        subprocess.run(["git", "add", "docs/PRD.md"], cwd=str(PROJECT_DIR))
        print("  prd stats... ✓ (updated)")
        return True
    else:
        print("  prd stats... ✓ (no change)")
        return False


if __name__ == "__main__":
    update_prd()
