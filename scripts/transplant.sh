#!/bin/bash
# 一键移植 CineOS 测试框架到目标项目
# 用法: transplant.sh [目标目录]
#   transplant.sh ~/my-new-project
#   transplant.sh .                    # 当前目录

set -e

TEMPLATE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_DIR="${1:-.}"

# 解析为绝对路径
TARGET_DIR=$(cd "$TARGET_DIR" 2>/dev/null && pwd || mkdir -p "$TARGET_DIR" && cd "$TARGET_DIR" && pwd)

echo "══════════════════════════════════"
echo "  Transplant CI/CD Framework"
echo "══════════════════════════════════"
echo "  From: $TEMPLATE_DIR"
echo "  To:   $TARGET_DIR"
echo "──────────────────────────────────"

# 不允许覆盖模板自身
if [ "$TEMPLATE_DIR" = "$TARGET_DIR" ]; then
    echo "ERROR: target is the template itself"
    exit 1
fi

# 复制文件（不覆盖已存在的用户文件，除非是模板文件）
copy_if_missing() {
    local src="$1"
    local dst="$2"
    mkdir -p "$(dirname "$dst")"
    if [ -f "$dst" ]; then
        echo "  skip (exists): $(basename "$dst")"
    else
        cp "$src" "$dst"
        echo "  copy: $(basename "$dst")"
    fi
}

copy_always() {
    local src="$1"
    local dst="$2"
    mkdir -p "$(dirname "$dst")"
    cp "$src" "$dst"
    echo "  copy: $(basename "$dst")"
}

echo ""
echo "── Scripts ──"
mkdir -p "$TARGET_DIR/scripts"
for f in "$TEMPLATE_DIR"/scripts/*.sh "$TEMPLATE_DIR"/scripts/*.py; do
    [ -f "$f" ] || continue
    BN=$(basename "$f")
    # transplant.sh 本身不复制
    [ "$BN" = "transplant.sh" ] && continue
    copy_always "$f" "$TARGET_DIR/scripts/$BN"
done

echo ""
echo "── CI/CD ──"
copy_always "$TEMPLATE_DIR/.github/workflows/ci.yml" "$TARGET_DIR/.github/workflows/ci.yml"
copy_always "$TEMPLATE_DIR/.github/workflows/release.yml" "$TARGET_DIR/.github/workflows/release.yml"
copy_always "$TEMPLATE_DIR/.github/dependabot.yml" "$TARGET_DIR/.github/dependabot.yml"

echo ""
echo "── Build ──"
copy_if_missing "$TEMPLATE_DIR/Makefile" "$TARGET_DIR/Makefile"
copy_if_missing "$TEMPLATE_DIR/justfile" "$TARGET_DIR/justfile"

echo ""
echo "── Tests ──"
mkdir -p "$TARGET_DIR/tests/unit/general" "$TARGET_DIR/tests/integration"
copy_if_missing "$TEMPLATE_DIR/tests/unit/general/test_architecture.py" "$TARGET_DIR/tests/unit/general/test_architecture.py"

echo ""
echo "── Docs ──"
copy_if_missing "$TEMPLATE_DIR/docs/PRD.md" "$TARGET_DIR/docs/PRD.md"

echo ""
echo "── Config ──"
copy_if_missing "$TEMPLATE_DIR/.gitignore" "$TARGET_DIR/.gitignore"

# 设置权限
chmod +x "$TARGET_DIR"/scripts/*.sh 2>/dev/null || true

# 运行 setup
echo ""
echo "── Running setup ──"
cd "$TARGET_DIR"
bash scripts/setup.sh

echo ""
echo "══════════════════════════════════"
echo "  Done! Framework transplanted."
echo "══════════════════════════════════"
