# Repo2Resume Skill 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 superpowers:subagent-driven-development（推荐）或 superpowers:executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 实现一个 Claude Code skill `repo2resume`，深度分析本地代码仓库，提炼可验证的技术亮点，产出中文简历项目经历。

**架构：** 在 `.claude/skills/repo2resume/` 下放置 SKILL.md 主流程 + `scripts/collect-meta.sh`（确定性元信息采集）+ `references/`（亮点维度、成品模板、真实性 checklist）。SKILL.md 编排 6 步流程：确定目标 → 元信息采集 → 速览+规模判定 → 深扫（大项目并行子代理 / 小项目串行）→ 汇总+用户确认 → 成品生成。

**技术栈：** Markdown（SKILL.md + references）、Bash 3.2（collect-meta.sh，零依赖）、Claude Code skill 机制、dispatching-parallel-agents（并行子代理）。

**关联规格：** `docs/superpowers/specs/2026-07-07-repo2resume-skill-design.md`

---

## 文件结构

| 文件 | 职责 | 任务 |
|---|---|---|
| `.claude/skills/repo2resume/scripts/collect-meta.sh` | 确定性采集项目元信息（项目名/语言占比/代码量/commit/贡献者/工程设施/依赖/目录结构） | 任务 1 |
| `tests/test-collect-meta.sh` | 对 collect-meta.sh 的断言测试（自包含 fixture） | 任务 1 |
| `.claude/skills/repo2resume/references/truthfulness-checklist.md` | 成品落笔前的真实性把关清单 | 任务 2 |
| `.claude/skills/repo2resume/references/highlight-dimensions.md` | 7 个亮点表述维度的「看什么/怎么写」 | 任务 3 |
| `.claude/skills/repo2resume/references/resume-template.md` | 中文项目经历成品模板 + 好/差示例 | 任务 4 |
| `.claude/skills/repo2resume/SKILL.md` | 6 步主流程，串联 scripts 与 references | 任务 5 |
| （端到端验证记录） | 用真实项目跑完整流程 | 任务 6 |

**实现顺序依据**：规格第 13 节——先脚本（可独立验证）、再 references（约束与内容）、最后 SKILL.md（串联），末端到端验证。

**TDD 说明**：`collect-meta.sh` 是可执行代码，采用真正的测试驱动（任务 1）。4 个 markdown 文件是内容/指令，无运行时单测，其「验证」步骤为关键章节存在性检查（grep）+ 内容审查。SKILL.md 的验证靠任务 6 的端到端跑通。

---

## 任务 1：collect-meta.sh（确定性元信息采集）

**文件：**
- 创建：`.claude/skills/repo2resume/scripts/collect-meta.sh`
- 创建：`tests/test-collect-meta.sh`

- [ ] **步骤 1：编写失败的测试（含自包含 fixture）**

创建 `tests/test-collect-meta.sh`：

```bash
#!/usr/bin/env bash
# test-collect-meta.sh — 验证 collect-meta.sh 的采集项
# 自包含：动态创建临时 fixture，无需外部数据
set -u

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
  printf 'name: ci\n' > .github/workflows/ci.yml
  printf 'def test_add():\n    assert True\n' > tests/test_util.py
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
assert_contains "依赖含 express" "$OUT" "express"
assert_contains "目录结构含 src" "$OUT" "src"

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

rm -rf "$FIX" "$NG"
echo ""
if [ "$fail" = 0 ]; then echo "全部通过"; exit 0; else echo "存在失败"; exit 1; fi
```

- [ ] **步骤 2：运行测试验证失败**

运行：`bash tests/test-collect-meta.sh`
预期：FAIL —— `collect-meta.sh` 尚不存在，脚本路径错误或报「No such file」。

- [ ] **步骤 3：实现 collect-meta.sh**

创建 `.claude/skills/repo2resume/scripts/collect-meta.sh`：

```bash
#!/usr/bin/env bash
# collect-meta.sh — repo2resume skill 的确定性元信息采集
# 兼容 macOS 原生 bash 3.2；零外部依赖（不使用 cloc/tokei/linguist）
# 用法: collect-meta.sh [项目路径]   默认: 当前目录
# 输出: 一段 markdown，列出项目元信息供 Claude 速览

set -u

TARGET="${1:-.}"
if ! TARGET_ABS="$(cd "$TARGET" 2>/dev/null && pwd)"; then
  printf '错误：无法访问路径 "%s"\n' "$TARGET" >&2
  exit 1
fi
cd "$TARGET_ABS" || exit 1

# ---------- 工具函数 ----------
has() { [ -e "$1" ]; }
git_repo() { git rev-parse --is-inside-work-tree >/dev/null 2>&1; }

# 被分析的文件清单（git 仓库用跟踪文件，否则用 find 并排除噪声）
tracked_files() {
  if git_repo; then
    git ls-files 2>/dev/null
  else
    find . -type f \
      -not -path '*/.git/*' -not -path '*/node_modules/*' \
      -not -path '*/dist/*' -not -path '*/build/*' -not -path '*/.next/*' \
      -not -path '*/target/*' -not -path '*/venv/*' -not -path '*/.venv/*' \
      2>/dev/null | sed 's|^\./||'
  fi
}

# ---------- 输出 ----------
printf '## 项目元信息\n'

# 1) 项目名（package.json 优先，否则目录名）
name=""
if has package.json; then
  name=$(grep -m1 -oE '"name"[[:space:]]*:[[:space:]]*"[^"]*"' package.json 2>/dev/null \
        | sed -E 's/^.*"([^"]*)"$/\1/')
fi
[ -z "$name" ] && name="$(basename "$TARGET_ABS")"
printf -- '- 名称: %s\n' "$name"

# 2) 主要语言与扩展名占比（按代码行数）
lang_field="$(tracked_files | while IFS= read -r f; do
  [ -z "$f" ] && continue
  ext="${f##*.}"
  [ "$ext" = "$f" ] && continue              # 无扩展名跳过
  [ "${#ext}" -gt 6 ] && continue            # 扩展名过长跳过
  case "$ext" in [A-Za-z]*) ;; *) continue ;; esac
  [ -f "$f" ] || continue
  lines=$(wc -l < "$f" 2>/dev/null | tr -dc '0-9')
  [ -n "$lines" ] && printf '%s\t%s\n' "$ext" "$lines"
done | awk -F'\t' '{ s[$1]+=$2 } END { for(e in s) printf "%d\t%s\n", s[e], e }' \
  | sort -rn | head -8 \
  | awk -F'\t' '{ sum+=$1; rec[NR]=$1"\t"$2 } END {
       for(i=1;i<=NR;i++){ split(rec[i],d,"\t");
         p=(sum>0)?d[1]*100/sum:0; printf "%s(%.0f%%) ",d[2],p } print "" }')"
printf -- '- 主要语言: %s\n' "${lang_field:-未知}"

# 3) 代码量（总行数）
total_lines="$(tracked_files | while IFS= read -r f; do
  [ -z "$f" ] && continue; [ -f "$f" ] || continue
  wc -l < "$f" 2>/dev/null | tr -dc '0-9'
done | awk '{s+=$1} END{print s+0}')"
printf -- '- 代码量: %s 行\n' "$total_lines"

# 4) commit 数 + 时间跨度（仅 git 仓库）
if git_repo; then
  commit_count=$(git rev-list --count HEAD 2>/dev/null || echo 0)
  first_date=$(git log --reverse --format='%ad' --date=short 2>/dev/null | head -1)
  last_date=$(git log -1 --format='%ad' --date=short 2>/dev/null)
  printf -- '- commit: %s · 时间跨度: %s → %s\n' \
    "$commit_count" "${first_date:-?}" "${last_date:-?}"
else
  printf -- '- commit: 非 git 仓库（无 commit 信息）\n'
fi

# 5) 贡献者数（仅 git 仓库）
if git_repo; then
  contribs=$(git shortlog -sn HEAD 2>/dev/null | wc -l | tr -dc '0-9')
  printf -- '- 贡献者: %s\n' "${contribs:-?}"
fi

# 6) 工程设施探测
ci=no; docker=no; tests=no; lint=no
has .github/workflows && ci=yes
{ has Dockerfile || has docker-compose.yml || has docker-compose.yaml; } && docker=yes
{ has tests || has test || has __tests__ || has spec; } && tests=yes
{ has .eslintrc.json || has .eslintrc.js || has .eslintrc.yml || has .eslintrc \
  || has .prettierrc || has .rubocop.yml || has .stylelintrc \
  || has ruff.toml || has .flake8; } && lint=yes
printf -- '- 工程设施: CI(%s) Docker(%s) tests(%s) lint(%s)\n' "$ci" "$docker" "$tests" "$lint"

# 7) 依赖清单（package.json 提取包名；其余清单文件报告路径由 Claude 解读）
deps=""
if has package.json; then
  deps=$(grep -oE '"[^"]+"[[:space:]]*:[[:space:]]*"[^"]*"' package.json 2>/dev/null \
    | sed -E 's/^"([^"]+)".*/\1/' \
    | grep -vE '^(name|version|description|main|type|license|author|keywords|scripts|private|engines|module|browser|types|typings|exports|repository|bugs|homepage|contributors|config|workspaces)$' \
    | tr '\n' ' ')
fi
dep_files=""
for df in requirements.txt pom.xml build.gradle build.gradle.kts go.mod Cargo.toml Gemfile composer.xml; do
  has "$df" && dep_files="$dep_files $df"
done
printf -- '- 依赖: %s%s\n' "$deps" "$([ -n "$dep_files" ] && echo "· 清单文件:$dep_files")"

# 8) 目录结构（顶层目录，排除噪声，去重）
printf -- '- 目录结构:\n'
if git_repo; then tree_src="$(git ls-files 2>/dev/null)"; else tree_src="$(find . -type f -not -path '*/.git/*' 2>/dev/null | sed 's|^\./||')"; fi
printf '%s\n' "$tree_src" | awk -F/ 'NF>=2 { print $1 } NF==1 { print "(根级文件)" }' \
  | sort -u | head -30 | while IFS= read -r d; do printf '    - %s\n' "$d"; done
```

> 实现提示：若某断言失败，按报错定位。常见坑：macOS 的 `wc -l` 输出带前导空格 → 已用 `tr -dc '0-9'` 清理；`grep -oE` 在 BSD grep 可用；`set -u` 下引用未定义变量需用 `${var:-}`。

- [ ] **步骤 4：运行测试验证通过**

运行：`bash tests/test-collect-meta.sh`
预期：PASS —— 所有断言 ✓，末尾「全部通过」。

- [ ] **步骤 5：赋予执行权限并 commit**

```bash
chmod +x .claude/skills/repo2resume/scripts/collect-meta.sh
git add .claude/skills/repo2resume/scripts/collect-meta.sh tests/test-collect-meta.sh
git -c user.name="myrice" -c user.email="myrice@local" commit -m "feat(repo2resume): 添加 collect-meta.sh 元信息采集脚本及测试"
```

---

## 任务 2：references/truthfulness-checklist.md

**文件：**
- 创建：`.claude/skills/repo2resume/references/truthfulness-checklist.md`

- [ ] **步骤 1：编写文件完整内容**

创建 `.claude/skills/repo2resume/references/truthfulness-checklist.md`：

````markdown
# 真实性 Checklist

repo2resume 落笔写成品前的最终把关。简历项目经历最大的风险是夸大与编造——面试官一追问即穿帮。本清单用于在生成成品前逐条核验。

## 落笔前自检（每一条候选亮点都要过）

1. **有证据吗？** 每条亮点必须能在代码里指出 `file:line`。找不到出处的，删掉或降级为「待确认」。
2. **量化数据可证吗？** 性能提升 %、QPS、用户数、转化率……只要不是代码里写死的，一律进「待确认点」，绝不替求职者编数字。
3. **是个人贡献还是团队成果？** 贡献者 >1 的项目尤其小心：
   - 代码能证明「项目用了 X」，不能直接等于「我做了 X」
   - 涉及个人角色的表述（设计 / 主导 / 独立完成）→ 进「待确认点」让求职者确认
4. **用词诚实吗？**
   - 「参与」vs「主导」vs「独立完成」——按证据强度选词
   - 「基于 X」vs「自研 X」——用了开源框架就别说是自研
   - 「了解」vs「熟悉」vs「精通」——量化后才用「精通」
5. **有没有未经证实的修饰词？** 「高并发」「百万级」「海量」「业界领先」——没有数据支撑就删掉。
6. **技术细节准确吗？** 不能把「用了 Redis」说成「自研缓存中间件」；不能把「调用了 API」说成「实现了算法」。

## 待确认点的标注规范

成品中凡来自「待确认点」的量化项，统一用 `*` 标注，并在末尾注明：

> （*标注项为需你确认的业务 / 效果数据，skill 不会替你编造）

## 证据强度分级

- **强**：代码中有明确实现（如 `CacheConfig.java` 里写了二级缓存逻辑）→ 可直接陈述
- **中**：代码有相关迹象但需推断（如存在缓存调用但配置在别处）→ 陈述时保守措辞
- **弱**：仅从结构 / 依赖推测（如引入了某库但未见关键使用）→ 仅作线索，不单独成亮点
````

- [ ] **步骤 2：验证关键章节存在**

运行：`grep -cE '^(## |[0-9]+\. )' .claude/skills/repo2resume/references/truthfulness-checklist.md`
预期：输出 ≥ 3（至少含「落笔前自检」「待确认点的标注规范」「证据强度分级」三个章节 + 6 条自检项）。

- [ ] **步骤 3：Commit**

```bash
git add .claude/skills/repo2resume/references/truthfulness-checklist.md
git -c user.name="myrice" -c user.email="myrice@local" commit -m "docs(repo2resume): 添加真实性 checklist"
```

---

## 任务 3：references/highlight-dimensions.md

**文件：**
- 创建：`.claude/skills/repo2resume/references/highlight-dimensions.md`

- [ ] **步骤 1：编写文件完整内容**

创建 `.claude/skills/repo2resume/references/highlight-dimensions.md`：

````markdown
# 亮点提炼维度

子代理按「代码层面」分 4 组扫（架构 / 工程 / 性能 / 业务），主流程再按以下 7 个「表述维度」把发现组织成简历亮点。每个维度给出「看什么代码迹象 + 推荐句式」。

## 1. 技术栈与选型
- **看什么**：依赖清单、框架配置、技术选型痕迹
- **句式**：「基于 <技术> 实现 <能力>」；对标目标岗位关键词时优先呈现
- **示例**：「基于 Spring Cloud + Nacos 构建微服务，实现服务注册发现与配置中心」

## 2. 架构设计
- **看什么**：目录分层、模块划分、设计模式、状态管理、数据流、可扩展性设计
- **句式**：「采用 <架构 / 模式> 解决 <问题>，支持 <扩展性收益>」
- **示例**：「采用 DDD 分层 + 六边形架构，领域逻辑与基础设施解耦，新增支付渠道仅需实现接口」

## 3. 核心功能 / 难点攻关
- **看什么**：核心业务逻辑、关键算法、复杂功能实现、技术难点突破
- **句式**：「攻克 <难点>，通过 <方案> 实现 <能力>」
- **示例**：「攻克订单超卖问题，基于 Redis Lua 脚本实现原子扣减」

## 4. 性能优化
- **看什么**：缓存、并发 / 异步、查询优化、懒加载、批处理、连接池、体积优化
- **句式**：「通过 <手段>，<指标> 从 X 优化到 Y」——**效果数据若无证据则标 `*` 待确认**
- **示例**：「设计 Caffeine + Redis 二级缓存，热点查询 P99 从 320ms 降至 60ms*」

## 5. 工程实践
- **看什么**：构建工具链、测试与覆盖率、CI/CD、容器化、lint、错误处理、日志、监控、文档
- **句式**：「搭建 / 引入 <实践>，实现 <质量 / 效率收益>」
- **示例**：「搭建 GitLab CI + Argo CD 流水线，上线从 2h 手动缩至 10min 自动化」

## 6. 稳定性与安全
- **看什么**：错误处理、熔断限流、监控告警、安全防护（鉴权 / 加密 / 防注入）、容灾
- **句式**：「通过 <机制> 保障 <稳定性 / 安全性指标>」
- **示例**：「引入 Sentinel 熔断限流 + 慢查询告警，接口可用性 99.99%*」

## 7. 业务价值与规模
- **看什么**：解决的业务问题、核心指标、数据规模、业务效果
- **句式**：「支撑 <业务场景>，<规模 / 效果>」——**规模与效果数据通常需求职者确认，标 `*`**
- **示例**：「支撑日均订单 50w*、大促峰值 QPS 8k* 的订单履约场景」

## 维度 → 子代理映射（参考）

| 子代理 | 主要覆盖维度 |
|---|---|
| A 架构与设计 | 1 技术栈、2 架构 |
| B 工程实践 | 5 工程、6 稳定性（工程部分） |
| C 性能与优化 | 4 性能 |
| D 业务与难点 | 3 难点、6 安全、7 业务价值 |
````

- [ ] **步骤 2：验证关键章节存在**

运行：`grep -cE '^## [0-9]\.' .claude/skills/repo2resume/references/highlight-dimensions.md`
预期：输出 `7`（7 个维度章节）。

- [ ] **步骤 3：Commit**

```bash
git add .claude/skills/repo2resume/references/highlight-dimensions.md
git -c user.name="myrice" -c user.email="myrice@local" commit -m "docs(repo2resume): 添加 7 个亮点提炼维度"
```

---

## 任务 4：references/resume-template.md

**文件：**
- 创建：`.claude/skills/repo2resume/references/resume-template.md`

- [ ] **步骤 1：编写文件完整内容**

创建 `.claude/skills/repo2resume/references/resume-template.md`：

````markdown
# 中文项目经历成品模板

repo2resume 最终产出的「项目经历」采用以下结构。每条亮点遵循「动作 + 技术 + 证据 / 效果」，量化数据未确认时标 `*`。

## 成品结构

```text
【项目名称】 角色 · 时间跨度
项目简介：<一两句：做什么 + 技术栈 + 规模>
技术亮点：
• <动作> + <技术> + <证据 file:line / 效果>
• …（4-6 条）
成果：<量化业务效果，均经确认；未确认项标 *>
```

## 元素说明

- **项目名称**：中文名优先（取自 README 或求职者确认）
- **角色**：由求职者确认（后端开发 / 核心开发 / 负责人…），代码无法推断角色
- **时间跨度**：取自 git 提交时间跨度，但需求职者确认是否完整
- **项目简介**：一句话说清「做什么」，附主要技术栈与规模（规模标 `*`）
- **技术亮点**：4-6 条，从「事实 + 候选亮点」清单中按目标岗位优先级选取；每条附 `evidence: file:line`
- **成果**：业务效果（可用性 / 收入 / 效率），数据须求职者确认

## 好 / 差对比

❌ **差**（空泛、夸大、无技术细节）：

```text
负责后端开发，做了性能优化，提升了系统性能，保证高可用。
```

问题：无具体技术、无量化、无证据、「高可用」无支撑。

✅ **好**（具体、可验证、诚实）：

```text
基于 Redis 实现热点数据二级缓存，列表接口 P99 从 800ms 降至 120ms* —
evidence: src/cache/CacheService.java:42
```

优点：具体技术（Redis 二级缓存）、可验证（有 evidence）、量化标注待确认。

## 目标岗位对齐（当用户提供 JD 时）

- 从「事实 + 候选亮点」清单中，优先选取与 JD 关键词匹配的亮点
- 把匹配度高的亮点排在前面
- 技术栈表述尽量使用 JD 中的术语（如 JD 说「高并发」而你确有相关实现，可保守呈现并标注证据）
- 不匹配的亮点保留但不突出
````

- [ ] **步骤 2：验证关键章节存在**

运行：`grep -cE '^## (成品结构|元素说明|好 / 差对比|目标岗位对齐)' .claude/skills/repo2resume/references/resume-template.md`
预期：输出 `4`（四个核心章节）。

- [ ] **步骤 3：Commit**

```bash
git add .claude/skills/repo2resume/references/resume-template.md
git -c user.name="myrice" -c user.email="myrice@local" commit -m "docs(repo2resume): 添加中文项目经历成品模板"
```

---

## 任务 5：SKILL.md（主流程，串联上述）

**文件：**
- 创建：`.claude/skills/repo2resume/SKILL.md`

- [ ] **步骤 1：编写文件完整内容**

创建 `.claude/skills/repo2resume/SKILL.md`：

````markdown
---
name: repo2resume
description: 深度分析本地代码仓库，提炼可验证的技术亮点，产出中文简历项目经历。当用户要把自己的项目写成简历项目经历/求职项目描述时使用。
---

# Repo2Resume：把代码仓库提炼成简历项目经历

本 skill 深入分析一个本地代码仓库，提炼出**有文件证据支撑**的技术亮点，先与求职者确认事实，再产出一份扎实、可信、对口的中文简历项目经历。

**核心原则：可验证。** 每条亮点都能在代码里找到出处（`file:line`），每个量化数字都经求职者本人确认——绝不编造。

## 何时使用

当用户说类似以下的话时启用：
- 「帮我把这个项目写成简历上的项目经历」
- 「分析一下这个仓库，提炼求职亮点」
- 「我要投简历，这个项目怎么写」

## 输入

- **目标仓库路径**（必需）：本地路径，或当前目录
- **目标岗位 / JD**（可选）：提供时，亮点排序向岗位靠拢

## 流程（6 步）

### ① 确定目标 + 可选岗位
向用户确认要分析的仓库路径；询问是否有目标岗位 / JD（可选）。若用户未给路径，默认当前目录并告知。

### ② 元信息采集
运行确定性脚本采集硬事实。脚本位于本 skill 目录下的 `scripts/collect-meta.sh`，请用其绝对路径执行（skill 目录即本 SKILL.md 所在目录）：

```bash
bash "<skill目录>/scripts/collect-meta.sh" "<仓库路径>"
```

阅读其 markdown 输出，形成对项目规模、技术栈、工程设施的初步认知。

### ③ 全局速览 + 规模判定
读 README（如有）+ 元信息 + 顶层结构，理解「项目做什么」。然后判定规模，决定走 ④a 还是 ④b：

**判为小项目（走 ④b 串行）**，满足任一：
- 非 git 仓库且代码量 < 500 行
- 单语言、单一入口、无明显分层（如单脚本工具）
- 顶层结构简单、无复杂模块

否则走 **④a 并行深扫**。向用户说明你的判定与理由。

### ④ 深扫

**④a 大项目 —— 并行子代理（推荐使用 superpowers:dispatching-parallel-agents）**

spawn 4 个子代理，按代码层面分工深扫，每个返回统一格式：

| 子代理 | 看什么 |
|---|---|
| A 架构与设计 | 分层、模块、设计模式、选型、状态管理、数据流 |
| B 工程实践 | 构建链、测试、CI/CD、容器化、lint、错误处理、日志 |
| C 性能与优化 | 缓存、并发、查询优化、懒加载、批处理、资源管理 |
| D 业务与难点 | 核心业务、复杂功能、难点攻关、安全、可扩展性、集成 |

子代理规约：
- 类型 `general-purpose`，**只读分析，禁止修改任何文件**
- 读关键文件**全文**（非 excerpt）以提炼真实亮点
- 每条候选亮点附 `file:line` 证据 + 证据强度（强 / 中 / 弱）+ 依赖确认项
- 只负责「带证据地发现」，**不写简历文字**

子代理统一返回格式：

```text
## 维度：<名称>
### 发现的事实（必附证据）
- <事实> — evidence: src/x.py:42
### 候选亮点
- <一句话亮点> | 证据强度: 强/中/弱 | 依赖确认: <需用户补充 或 无>
### 待确认点
- <量化/角色/规模等需用户确认的>
```

**④b 小项目 —— 串行精读**

由你直接串行精读关键文件，产出与上面同格式的发现。

### ⑤ 汇总 + 用户确认
1. 汇总（④a 各子代理 或 ④b 你的发现），去重整合
2. 对照本 skill 的 `references/highlight-dimensions.md`，把发现映射到 7 个表述维度
3. 用 `references/truthfulness-checklist.md` 逐条核验：剔除无证据的、把不可证量化数据移入待确认、区分个人 / 团队贡献
4. 输出统一的「**事实 + 候选亮点 + 待确认点**」清单给用户，明确区分：
   - ✅ 可验证事实（附 `file:line`）
   - ❓ 待确认点（量化数据、个人角色、业务规模——需求职者补充）
5. **暂停，等待用户确认 / 补充**。不要在确认前写成品。

### ⑥ 成品生成
用户确认后，按 `references/resume-template.md` 生成中文项目经历：
- 项目简介 + 技术栈 + 4-6 条技术亮点（每条附 evidence）+ 成果
- 量化数据只保留用户已确认的；未确认的以 `*` 标注
- 若用户提供了目标岗位，亮点排序向岗位靠拢
- 落笔前再过一遍 truthfulness-checklist

## 关键约束（贯穿全程）
- 每条亮点必附 `file:line` 证据
- 量化数据（性能 %、QPS、用户数）非代码可证 → 进待确认，**绝不编造**
- 区分个人贡献 vs 团队成果（`collect-meta` 的贡献者数辅助判断）
- 用词诚实：参与 / 主导、基于 / 自研、了解 / 精通
````

- [ ] **步骤 2：验证 frontmatter 与流程章节**

运行：`grep -cE '^(name:|description:|### [①②③④⑤⑥])' .claude/skills/repo2resume/SKILL.md`
预期：输出 ≥ 8（name + description + 6 个步骤标题）。

- [ ] **步骤 3：Commit**

```bash
git add .claude/skills/repo2resume/SKILL.md
git -c user.name="myrice" -c user.email="myrice@local" commit -m "feat(repo2resume): 添加 SKILL.md 主流程（6 步）"
```

---

## 任务 6：端到端验证

**文件：**
- 无新增文件；产出验证记录（可口头/临时文件，不入库）

- [ ] **步骤 1：选一个真实项目作为被分析对象**

建议用本仓库自身（`Repo2Resume-skill`，git 仓库、含 docs）或父目录下任一真实代码仓库。记下其绝对路径 `<REPO>`。

- [ ] **步骤 2：手动驱动完整 6 步流程**

以 AI 工作者身份，严格按 SKILL.md 执行：
1. 确定路径 `<REPO>`（可选目标岗位，如「后端开发」）
2. 运行 `bash .claude/skills/repo2resume/scripts/collect-meta.sh "<REPO>"`，确认输出含全部 8 类采集项且无报错
3. 速览 + 规模判定（本仓库属小项目 → 走 ④b 串行；若选大仓库应走 ④a 并行）
4. 深扫：产出「事实 + 候选亮点 + 待确认点 + 文件证据」（④b 直接读；④a 调度子代理）
5. 对照 highlight-dimensions + truthfulness-checklist，输出统一清单
6. （模拟用户确认后）按 resume-template 生成成品

- [ ] **步骤 3：验证关键不变量**

逐项确认：
- [ ] collect-meta.sh 输出无报错、8 类采集项齐全
- [ ] 每条候选亮点都有 `file:line` 证据（无裸亮点）
- [ ] 所有量化数据都在「待确认点」里，**成品中无一被编造**
- [ ] 成品结构符合 resume-template（项目名/角色/时间/简介/亮点 4-6 条/成果）
- [ ] 贡献者 >1 时，个人角色表述已进入待确认而非直接断言

- [ ] **步骤 4：修复并 commit（若发现问题）**

若端到端发现 SKILL.md 指令歧义、脚本 bug 或 references 缺口，回到对应任务修复后 commit：

```bash
git -c user.name="myrice" -c user.email="myrice@local" commit -am "fix(repo2resume): 端到端验证修复 <具体问题>"
```

若无问题，本任务无需 commit，流程结束。

---

## 自检（规格覆盖度 / 占位符 / 一致性）

**1. 规格覆盖度**（逐节对照规格）：
- §4 文件结构 → 任务 1（脚本+测试）、2/3/4（3 个 references）、5（SKILL.md）✓
- §5 核心流程 6 步 → 任务 5 SKILL.md 完整实现 ①-⑥ ✓
- §6 collect-meta.sh 采集项（8 类）→ 任务 1 脚本 + 测试覆盖 ✓
- §7 并行子代理编排（4 维度 + 返回格式）→ 任务 5 SKILL.md ④a ✓
- §8 references 内容 → 任务 2/3/4 ✓
- §9 SKILL.md 骨架 → 任务 5 ✓
- §10 成品示例 → 任务 4 resume-template + 任务 6 端到端验证 ✓
- §11 真实性机制 → 任务 2 checklist + 任务 5 约束 + 任务 6 不变量验证 ✓
- §13 实现顺序 → 任务 1→2→3→4→5→6 遵循 ✓

**2. 占位符扫描**：无 TODO / 待定 / 「类似任务 N」 / 空测试。每个 markdown 文件给出完整内容；脚本给出完整实现。✓

**3. 一致性**：
- 子代理维度名（A 架构/B 工程/C 性能/D 业务）在 SKILL.md（任务 5）与 highlight-dimensions（任务 3）映射表一致 ✓
- 返回格式（事实/候选亮点/待确认点 + evidence）在 SKILL.md、规格、truthfulness-checklist 表述一致 ✓
- `collect-meta.sh` 采集项与测试断言、SKILL.md 步骤②引用一致 ✓
- 量化数据「标 `*` 待确认」在 truthfulness-checklist、resume-template、SKILL.md 约束三处一致 ✓

**无遗漏、无占位符、命名一致。计划可执行。**
