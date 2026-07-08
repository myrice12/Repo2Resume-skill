# Repo2Resume 📄→💼

> 你的代码那么能打，简历怎么还在写「负责后端开发，做了性能优化」？

把任意本地代码仓库喂进来，深度分析、提炼**有据可查**的技术亮点，产出一份面试官追问也不慌的中文简历项目经历。

**一句话承诺：每条亮点都能在代码里找到出处，每个数字都经过你本人确认——绝不编造。**

---

## 🤔 为什么需要它

写简历项目经历通常是个两难：

- **自己写** → 容易变成「负责后端，做了优化，提升了性能」。空泛、没技术细节，面试官看完只想打哈欠 😴
- **AI 一把梭** → 「性能提升 1000%，支撑亿级并发」。听起来很猛，面试官一追问就穿帮 🚨——因为这些数字是编的

Repo2Resume 走第三条路：**真正去读你的代码**，把里面的技术含量挖出来，附上 `file:line` 证据；代码证明不了的数字（QPS、用户量、提升幅度），先列出来让你确认，**绝不替你吹**。

---

## ✨ 特色

| | |
|---|---|
| 🔍 **可验证** | 每条技术亮点都附 `file:line` 证据，找不到出处的进不了简历 |
| 🚫 **不编造** | 量化数据代码证不了的，一律标 `*` 待确认，绝不凭空生成 |
| 🧠 **深度分析** | 大项目派 4 个子代理并行深扫（架构 / 工程 / 性能 / 业务），不放过真实技术含量 |
| 🎯 **岗位对齐** | 给个目标 JD，亮点排序自动向岗位关键词靠拢 |
| 🛡️ **诚实把关** | 区分「个人贡献」vs「团队成果」；「基于 Redis」不会被写成「自研缓存中间件」 |
| 🇨🇳 **中文友好** | 面向国内求职的项目经历结构（项目简介 + 技术栈 + 分点亮点 + 成果） |
| ⚡ **零依赖** | 元信息采集脚本兼容 macOS 原生 bash 3.2，不依赖 cloc / tokei / linguist |

---

## 📦 安装

这是一个 [Claude Code](https://claude.com/claude-code) skill。

```bash
# 克隆仓库（把 your-username 换成你自己的）
git clone https://github.com/your-username/Repo2Resume-skill.git
cd Repo2Resume-skill

# 全局可用（推荐）：软链到用户级 skills 目录，随仓库更新自动同步
ln -s "$PWD/.claude/skills/repo2resume" ~/.claude/skills/repo2resume
# 或直接复制为独立副本
cp -r .claude/skills/repo2resume ~/.claude/skills/
```

只想在某个项目里用？把 `.claude/skills/repo2resume/` 放进那个项目的 `.claude/skills/` 即可。

> 装完重启 Claude Code 确保 skill 被识别，或在会话里输入 `/repo2resume` 直接调用。

---

## 🚀 快速开始

**用起来只需一句话：**

```
帮我把 /path/to/your/project 写成简历项目经历
```

想更对口？带上目标岗位：

```
分析一下 /path/to/my-app，我投的是「后端开发」
```

skill 会带你走完 6 步流程，**中途会暂停，给你一份「事实 + 待确认点」清单**。这一步请认真过——简历的诚信，就靠这道关。

---

## 🔧 它怎么工作（6 步）

```
① 确定目标 + 可选岗位
        │
② 元信息采集  ← collect-meta.sh 确定性采集 8 类硬事实
        │       (语言占比 / 代码量 / commit / 贡献者 / 工程设施 / 依赖 / 目录结构)
③ 全局速览 + 规模判定  ──→  小项目？走 ④b 串行精读
        │                    大项目？走 ④a 并行子代理
④ 深扫代码  ──→  4 个子代理分维度挖：A 架构 / B 工程 / C 性能 / D 业务
        │       每条发现附 file:line 证据 + 证据强度（强/中/弱）
⑤ 汇总 + 用户确认  ──→  ⏸ 暂停！输出「事实 + 候选亮点 + 待确认点」
        │                 你来确认哪些数字是真的、你的角色是什么
⑥ 生成成品  ──→  按模板落笔，未确认的量化数据标 *
```

**关键在第 ⑤ 步的暂停**——skill 不会闷头写完一份可能含水分的简历塞给你，而是先把「能证明的」和「需要你确认的」分清楚，确认后才落笔。

---

## 📁 项目结构

```
Repo2Resume-skill/
├── .claude/skills/repo2resume/
│   ├── SKILL.md                       # 主流程（6 步指令）
│   ├── scripts/
│   │   └── collect-meta.sh            # 确定性元信息采集（bash 3.2，零依赖）
│   └── references/
│       ├── highlight-dimensions.md    # 7 个亮点表述维度 + 句式
│       ├── truthfulness-checklist.md  # 真实性把关清单（不编造底线）
│       └── resume-template.md         # 中文项目经历模板 + 好/差示例
├── tests/
│   └── test-collect-meta.sh           # 自包含测试（19 断言）
└── docs/superpowers/
    ├── specs/                         # 设计规格
    └── plans/                         # 实现计划
```

---

## 💡 设计哲学：可验证

市面上不少「AI 写简历」工具的通病是**幻觉**——生成听起来很专业、实则经不起追问的内容。Repo2Resume 把「可验证」作为不可妥协的核心：

- **证据驱动**：亮点来自真实代码，不是模型脑补
- **确认前置**：量化数据由求职者背书，而非 AI 代劳
- **诚实措辞**：用证据强度决定用词（「参与」vs「主导」、「基于」vs「自研」）

说白了：**它帮你把代码里的真东西讲清楚，但不帮你撒谎。** 面试时每一条你都答得上来，因为代码里真有。

---

## ⚠️ 边界（它不做什么）

为了聚焦，当前版本刻意不做这些（YAGNI）：

- ❌ 自动 clone GitHub 仓库（输入仅限本地路径 / 当前目录）
- ❌ 批量处理多个项目（一次一个，多次调用）
- ❌ 排版完整简历（只产出「项目经历」段落）
- ❌ 英文输出（聚焦中文，双语留待未来）

需要的话，这些都是未来可以加的方向。

---

## 🧪 开发

```bash
# 跑 collect-meta.sh 的测试
bash tests/test-collect-meta.sh

# 对任意项目采集元信息
bash .claude/skills/repo2resume/scripts/collect-meta.sh /path/to/project
```

设计规格与实现计划见 [`docs/superpowers/`](docs/superpowers/)。

---

## 🤝 贡献

欢迎提 Issue 和 PR。二次开发前建议先读 [`docs/superpowers/specs/`](docs/superpowers/specs/) 下的设计规格，理解「可验证」这条核心约束的设计意图。

Happy job hunting 🍀
