.PHONY: setup test test-unit test-arch test-integration test-ci test-ci-parallel test-full test-fast \
       lint lint-fix type-check clean install-hooks \
       test-cov quality-gate session-report

# ── Setup ──
setup:
	pip install -e ".[dev]" 2>/dev/null || pip install -r requirements.txt

install-hooks:
	@chmod +x scripts/*.sh
	@ln -sf ../../scripts/pre-commit.sh .git/hooks/pre-commit
	@ln -sf ../../scripts/pre-push.sh .git/hooks/pre-push
	@echo "✓ pre-commit + pre-push hooks installed"

# ── Tests ──

# 快速: 单元测试（开发迭代用）
test-unit:
	python3 -m pytest tests/unit/ -q -n auto --dist loadfile 2>/dev/null || python3 -m pytest tests/unit/ -q

# 架构守卫: 边界 + 约束测试
test-arch:
	python3 -m pytest tests/unit/general/ -q

# 集成测试: 跨模块验证
test-integration:
	python3 -m pytest tests/integration/ -q

# CI 检查: unit + arch（PR 合并前）
test-ci: test-unit test-arch

# CI 并行: 按域并发跑测试
test-ci-parallel:
	@for dir in $$(find tests/unit -mindepth 1 -maxdepth 1 -type d); do \
		python3 -m pytest "$$dir" -q & \
	done; \
	wait; \
	echo "All parallel tests complete"

# 全量测试: 合并主分支前
test-full:
	python3 -m pytest tests/ -q

# 快速测试（alias）
test-fast: test-unit

# 默认 target
test: test-full

# 覆盖率
test-cov:
	python3 -m pytest tests/ --cov=src --cov-report=term-missing

# ── Rust (if applicable) ──

# Rust 测试
test-rust:
	@RUST_DIR=$$(find . -name "Cargo.toml" -maxdepth 2 -not -path "./.git/*" -exec dirname {} \; | head -1); \
	if [ -n "$$RUST_DIR" ]; then \
		cd "$$RUST_DIR" && $${CARGO:-cargo} test --quiet; \
	else \
		echo "No Rust project found, skipping"; \
	fi

# Rust 质量门禁
rust-gate:
	bash scripts/quality-gate.sh

# ── 代码质量 ──
lint:
	ruff check .

lint-fix:
	ruff check . --fix

type-check:
	mypy src/

# ── 质量门禁 + 报告 ──
quality-gate:
	bash scripts/quality-gate.sh

session-report:
	bash scripts/session-report.sh

coverage-trend:
	bash scripts/coverage-trend.sh

# ── 清理 ──
clean:
	find . -type d -name __pycache__ -exec rm -rf {} + 2>/dev/null || true
	find . -type d -name .pytest_cache -exec rm -rf {} + 2>/dev/null || true
	rm -rf .mypy_cache .ruff_cache dist *.egg-info test-results/
