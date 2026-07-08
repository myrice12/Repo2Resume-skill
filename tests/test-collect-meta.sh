#!/usr/bin/env bash
# test-collect-meta.sh — 验证 collect-meta.sh 的采集项
# 自包含：动态创建临时 fixture，无需外部数据
set -u

FIX=""
NG=""
trap 'rm -rf "$FIX" "$NG"' EXIT

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
COLLECT="$SCRIPT_DIR/../.claude/skills/repo2resume/scripts/collect-meta.sh"

fail=0
assert_contains() {
  local desc="$1" hay="$2" needle="$3"
  if printf '%s' "$hay" | grep -qF "$needle"; then
    printf '  ✓ %s\n' "$desc"
  else
    printf '  ✗ %s（未找到: %s）\n' "$desc" "$needle"
    fail=1
  fi
}

echo "=== 测试 1：git 项目 fixture ==="
FIX="$(mktemp -d)"
(
  cd "$FIX"
  git init -q
  git config user.email t@t; git config user.name tester
  mkdir -p src tests .github/workflows
  printf 'console.log("hi");\nconst x=1;\n' > src/index.js
  printf 'def add(a,b):\n    return a+b\n' > src/util.py
  printf '{\n  "name": "demo-app",\n  "dependencies": { "express": "^4", "lodash": "^4" }\n}\n' > package.json
  printf 'FROM node:18\n' > Dockerfile
  printf '{}\n' > .eslintrc.json
  printf 'name: ci\n' > .github/workflows/ci.yml
  printf 'def test_add():\n    assert True\n' > tests/test_util.py
  # 二进制/资源文件：100 行 .png，应被排除出语言占比与代码量
  for i in $(seq 1 100); do printf 'binary-data-line-%d\n' "$i"; done > logo.png
  # 生成物文件：package-lock.json（50 行，扩展名 .json）与 app.tsbuildinfo
  # （30 行，TS 增量缓存）——扩展名是常见源码，但本身是机器生成物，
  # 应被 is_genfile 按 basename 排除出语言占比与代码量
  printf '{\n  "name": "demo-app",\n  "lockfileVersion": 3,\n' > package-lock.json
  for i in $(seq 1 46); do printf '  "pkg-%d": "1.0.0",\n' "$i"; done >> package-lock.json
  printf '}\n' >> package-lock.json
  for i in $(seq 1 30); do printf '{"id":%d,"ver":1}\n' "$i"; done > app.tsbuildinfo
  git add -A
  git commit -qm "init"
  git commit -qm "second" --allow-empty
)
OUT="$(bash "$COLLECT" "$FIX")"
printf '%s\n' "$OUT"
echo "--- 断言 ---"
assert_contains "项目名取自 package.json" "$OUT" "demo-app"
assert_contains "语言占比含 js" "$OUT" "js"
assert_contains "代码量字段存在" "$OUT" "代码量:"
assert_contains "commit 计数=2" "$OUT" "commit: 2"
assert_contains "贡献者字段存在" "$OUT" "贡献者:"
assert_contains "CI 探测为 yes" "$OUT" "CI(✓)"
assert_contains "Docker 探测为 yes" "$OUT" "Docker(✓)"
assert_contains "tests 探测为 yes" "$OUT" "tests(✓)"
assert_contains "lint 探测为 yes" "$OUT" "lint(✓)"
assert_contains "依赖含 express" "$OUT" "express"
assert_contains "目录结构含 src" "$OUT" "src"

echo "--- 断言：二进制排除（logo.png 100 行） ---"
# 主要语言行不得包含 png（png 应被 is_nonsrc 排除）
lang_line="$(printf '%s\n' "$OUT" | grep '^- 主要语言:')"
if printf '%s' "$lang_line" | grep -qiE '\bpng\b'; then
  printf '  ✗ 主要语言排除了 png（实际: %s）\n' "$lang_line"; fail=1
else
  printf '  ✓ 主要语言不含 png\n'
fi
# 代码量应 < 100（若 png 的 100 行被错误计入，必 ≥100；排除后约为 13）
code_num="$(printf '%s\n' "$OUT" | grep '^- 代码量:' | grep -oE '[0-9]+' | head -1)"
code_num="${code_num:-0}"
if [ "$code_num" -lt 100 ] 2>/dev/null; then
  printf '  ✓ 代码量排除二进制后 < 100（实际: %s）\n' "$code_num"
else
  printf '  ✗ 代码量排除二进制后应 < 100（实际: %s）\n' "$code_num"; fail=1
fi

echo "--- 断言：生成物排除（package-lock.json 50 行 / app.tsbuildinfo 30 行） ---"
# 代码量应 < 50：若 package-lock.json 的 50 行被错误计入，总量将 ≥50；排除后约为 13
if [ "$code_num" -lt 50 ] 2>/dev/null; then
  printf '  ✓ 代码量排除生成物后 < 50（实际: %s）\n' "$code_num"
else
  printf '  ✗ 代码量排除生成物后应 < 50（实际: %s）\n' "$code_num"; fail=1
fi
# 主要语言行：json 占比不得被 lock 文件主导（lock 计入时 json 会达 80%+）
if printf '%s' "$lang_line" | grep -qE 'json\([89][0-9]%'; then
  printf '  ✗ 主要语言 json 占比被 lock 文件主导（实际: %s）\n' "$lang_line"; fail=1
else
  printf '  ✓ 主要语言 json 占比未被 lock 文件主导\n'
fi

echo ""
echo "=== 测试 2：非 git 目录 ==="
NG="$(mktemp -d)"
printf 'fn main() { println!("hi"); }\n' > "$NG/main.rs"
printf '[dependencies]\nserde = "1"\n' > "$NG/Cargo.toml"
OUT2="$(bash "$COLLECT" "$NG")"
printf '%s\n' "$OUT2"
assert_contains "非 git 标注" "$OUT2" "非 git"
assert_contains "语言含 rs" "$OUT2" "rs"
assert_contains "清单文件含 Cargo.toml" "$OUT2" "Cargo.toml"
assert_contains "lint 探测为 no" "$OUT2" "lint(✗)"

echo ""
if [ "$fail" = 0 ]; then echo "全部通过"; exit 0; else echo "存在失败"; exit 1; fi
