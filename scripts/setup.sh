#!/bin/bash
# 一键初始化项目 CI/CD 基础设施（完整版）
# 用法: bash scripts/setup.sh

set -e

PROJECT_DIR=$(cd "$(dirname "$0")/.." && pwd)
cd "$PROJECT_DIR"

echo "══════════════════════════════════"
echo "  Project CI/CD Setup (Full)"
echo "══════════════════════════════════"

# 1. 确保 git 仓库
if [ ! -d ".git" ]; then
    echo -n "  git init... "
    git init -q
    echo "✓"
fi

# 2. 安装 hooks
echo -n "  hooks... "
chmod +x scripts/*.sh
ln -sf ../../scripts/pre-commit.sh .git/hooks/pre-commit
ln -sf ../../scripts/pre-push.sh .git/hooks/pre-push
echo "✓ (pre-commit + pre-push)"

# 3. 创建目录结构
echo -n "  directories... "
mkdir -p src tests/{unit/general,integration} docs test-reports .devflow/tasks/{todo,doing,review,done} .devflow/logs
echo "✓"

# 4. 创建 PRD.md（如不存在）
if [ ! -f "docs/PRD.md" ]; then
    echo -n "  docs/PRD.md... "
    cat > docs/PRD.md << 'PRDEOF'
# Product Requirements Document

## Overview

<!-- Describe your project here -->

## Architecture

<!-- Describe architecture here -->

## Features

<!-- List features here -->

PRDEOF
    echo "✓ (created)"
else
    echo "  docs/PRD.md... ✓ (exists)"
fi

# 5. 创建架构守卫测试（如不存在）
if [ ! -f "tests/unit/general/test_architecture.py" ]; then
    echo -n "  arch test... "
    cat > tests/unit/general/test_architecture.py << 'TESTEOF'
"""Architecture guard tests — ensure module boundaries are not violated."""
import ast
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent.parent.parent

def _get_imports(filepath: Path) -> list[str]:
    try:
        tree = ast.parse(filepath.read_text())
    except SyntaxError:
        return []
    imports = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                imports.append(alias.name)
        elif isinstance(node, ast.ImportFrom) and node.module:
            imports.append(node.module)
    return imports

class TestArchitectureBoundaries:
    def test_no_circular_imports_in_core(self):
        """Core modules should not import from upper layers."""
        core_dir = PROJECT_ROOT / "src" / "core"
        if not core_dir.exists():
            return
        violations = []
        for py_file in core_dir.rglob("*.py"):
            for imp in _get_imports(py_file):
                if imp.startswith("src.api") or imp.startswith("api"):
                    violations.append(f"{py_file.name} imports {imp}")
        assert not violations, f"Core→API violations: {violations}"

    def test_tests_exist(self):
        """At least one test file should exist."""
        test_dir = PROJECT_ROOT / "tests" / "unit"
        if not test_dir.exists():
            return
        test_files = list(test_dir.rglob("test_*.py"))
        assert len(test_files) > 0, "No test files found"
TESTEOF
    echo "✓"
fi

# 6. 创建 conftest.py（如不存在）
if [ ! -f "tests/conftest.py" ]; then
    echo -n "  conftest... "
    cat > tests/conftest.py << 'CONFEOF'
"""Pytest root configuration."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
CONFEOF
    touch tests/__init__.py tests/unit/__init__.py tests/unit/general/__init__.py tests/integration/__init__.py
    echo "✓"
fi

# 7. 创建 .gitignore 条目（追加，不覆盖）
if [ -f ".gitignore" ]; then
    if ! grep -q "test-reports/" .gitignore 2>/dev/null; then
        echo -n "  .gitignore... "
        cat >> .gitignore << 'GIEOF'

# CI/CD auto-generated
test-reports/
.devflow/
.worktrees/
GIEOF
        echo "✓ (appended)"
    fi
else
    echo -n "  .gitignore... "
    cat > .gitignore << 'GIEOF'
# Python
__pycache__/
*.pyc
*.egg-info/
dist/
.venv/
.mypy_cache/
.ruff_cache/
.pytest_cache/

# CI/CD auto-generated
test-reports/
.devflow/
.worktrees/

# IDE
.idea/
.vscode/
*.swp

# OS
.DS_Store
Thumbs.db

# Env
.env
.env.local
GIEOF
    echo "✓ (created)"
fi

# 8. 检查工具可用性
echo ""
echo "── Tool Check ──"
for tool in python3 git ruff pytest just; do
    if command -v "$tool" &>/dev/null; then
        echo "  $tool... ✓ ($(command -v $tool))"
    else
        echo "  $tool... ✗ (not installed)"
    fi
done

# Rust (optional)
if command -v cargo &>/dev/null; then
    echo "  cargo... ✓ ($(cargo --version 2>/dev/null | head -1))"
fi

echo ""
echo "══ Setup Complete ══"
echo ""
echo "Usage:"
echo "  make test-unit          # Fast unit tests"
echo "  make test-ci            # CI check (unit + arch)"
echo "  make test-full          # Full test suite"
echo "  make test-cov           # Coverage report"
echo "  make lint               # Code linting"
echo "  make quality-gate       # Full quality gate"
echo "  make session-report     # Health report"
echo "  git commit              # Auto pre-commit gates + PRD stats"
echo ""
echo "DevFlow (task-driven workflow):"
echo "  just task-new \"desc\"    # Create task"
echo "  just plan T-xxx         # Plan in worktree"
echo "  just code T-xxx         # Code in worktree"
echo "  just test T-xxx         # Test in worktree"
echo "  just review T-xxx       # Review changes"
echo "  just merge T-xxx        # Merge to main"
echo ""
echo "Customize:"
echo "  scripts/pre-commit.sh        — Gate rules (CORE_PATTERN)"
echo "  scripts/update-prd-stats.py  — Scan rules (SCAN_CONFIG)"
echo "  scripts/incremental-check.sh — File-save checks"
echo "  .github/workflows/ci.yml     — CI pipeline"
echo "  tests/unit/general/          — Architecture guards"
