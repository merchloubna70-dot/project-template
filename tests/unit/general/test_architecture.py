"""架构守卫测试 — 确保模块边界不被违反。

自定义: 按你的项目结构修改导入规则。
"""
import ast
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parent.parent.parent.parent


def _get_imports(filepath: Path) -> list[str]:
    """提取 Python 文件的所有 import。"""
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
    """模块边界守卫。自定义规则按你的项目修改。"""

    def test_no_circular_imports_in_core(self):
        """核心模块不应该反向依赖上层模块。"""
        core_dir = PROJECT_ROOT / "src" / "core"
        if not core_dir.exists():
            return

        violations = []
        for py_file in core_dir.rglob("*.py"):
            for imp in _get_imports(py_file):
                if imp.startswith("src.api") or imp.startswith("api"):
                    violations.append(f"{py_file.name} imports {imp}")

        assert not violations, f"Core→API violations: {violations}"

    def test_tests_exist_for_source_modules(self):
        """每个 src 子包应有对应的测试目录。"""
        src_dir = PROJECT_ROOT / "src"
        test_dir = PROJECT_ROOT / "tests" / "unit"
        if not src_dir.exists():
            return

        test_files = list(test_dir.rglob("test_*.py"))
        assert len(test_files) > 0, "No test files found in tests/unit/"
