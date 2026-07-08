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

# 判断扩展名是否为「非源码」（二进制/资源/生成物），这类文件不应计入
# 语言占比与代码量。用扩展名黑名单而非 file 命令，零外部依赖。
# 参数：$1 = 已小写化的扩展名（无点，如 png、pyc）。返回：0=非源码，1=源码
is_nonsrc() {
  case "$1" in
    # 图片
    gif|jpg|jpeg|png|ico|svg|webp|bmp|tiff|tif) return 0 ;;
    # 二进制/编译产物
    pdf|exe|dll|so|o|a|class|jar|war|pyo|pyc|wasm|node) return 0 ;;
    # 压缩包
    zip|tar|gz|rar|7z|tgz|bz2|xz) return 0 ;;
    # 数据库
    db|sqlite|sqlite3) return 0 ;;
    # 快照/锁/映射/缓存/压缩产物
    snap|lock|map|min|cache) return 0 ;;
    # 字体
    woff|woff2|ttf|otf|eot) return 0 ;;
    # 媒体
    mp3|mp4|avi|mov|wav|webm|flac|ogg) return 0 ;;
    *) return 1 ;;
  esac
}

# 判断文件是否为「生成物」（包管理器锁文件 / 构建缓存 / 压缩产物 / source map）。
# 这类文件扩展名常是常见源码（.json/.js/.css），但本身是机器生成的，
# 会让语言占比与代码量严重失真（如 package-lock.json 把项目统计成 json 为主）。
# 故按 basename 整文件匹配排除——既不计入语言占比，也不计入代码量。
# 注意：*.tsbuildinfo 扩展名长度 >6，靠这里的 basename 模式匹配排除，
# 不依赖 is_nonsrc 的扩展名长度检查。
# 参数：$1 = 文件 basename（如 package-lock.json）。返回：0=生成物，1=非生成物
is_genfile() {
  case "$1" in
    # 精确名：包管理器锁文件
    package-lock.json|npm-shrinkwrap.json|yarn.lock|pnpm-lock.yaml) return 0 ;;
    poetry.lock|Pipfile.lock|Cargo.lock|go.sum|composer.lock|Gemfile.lock) return 0 ;;
    # 模式：TS 增量构建缓存、压缩产物、source map
    *.tsbuildinfo|*.min.js|*.min.css|*.min.mjs|*.map) return 0 ;;
    *) return 1 ;;
  esac
}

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

# 缓存一次被分析的文件清单（git 仓库用跟踪文件，否则用 find 并排除噪声）
# 后续语言占比/代码量/目录结构复用同一清单，避免重复执行 git ls-files/find
FILES="$(tracked_files)"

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

# 2) 主要语言与扩展名占比（按代码行数）+ 3) 代码量（总行数）
# 单趟遍历缓存的文件清单：一次同时产出「按扩展名汇总的行数」与「总行数」，
# 避免逐文件 wc 重复 fork 与多次执行 git ls-files/find
stats="$(printf '%s\n' "$FILES" | while IFS= read -r f; do
  [ -z "$f" ] && continue
  [ -f "$f" ] || continue
  # 先排除生成物（锁文件/构建缓存/压缩产物）：按 basename 整文件排除，
  # 既不计入语言占比也不计入代码量——在扩展名检查之前判断。
  is_genfile "$(basename "$f")" && continue
  lines=$(wc -l < "$f" 2>/dev/null | tr -dc '0-9')
  [ -n "$lines" ] || continue
  ext="${f##*.}"
  langok=0; langext=""
  if [ "$ext" != "$f" ] && [ "${#ext}" -le 6 ] && [[ "$ext" == [A-Za-z]* ]]; then
    # 合法扩展名的文件：若是非源码（二进制/资源/生成物），整条跳过——
    # 既不计入语言占比，也不计入代码量 total。
    # 扩展名小写化后再比对（tr 兼容 bash 3.2，无 ${var,,}）
    if is_nonsrc "$(printf '%s' "$ext" | tr 'A-Z' 'a-z')"; then
      continue
    fi
    langok=1; langext="$ext"
  fi
  printf '%s\t%s\t%s\n' "$langok" "$langext" "$lines"
done | awk -F'\t' '
  { total += $3; if ($1 == 1) s[$2] += $3 }
  END {
    print "TOTAL\t" (total + 0)
    for (e in s) print "LANG\t" s[e] "\t" e
  }')"
total_lines="$(printf '%s\n' "$stats" | awk -F'\t' '$1 == "TOTAL" { print $2 }')"
lang_field="$(printf '%s\n' "$stats" | awk -F'\t' '$1 == "LANG" { print $2 "\t" $3 }' \
  | sort -rn | head -8 \
  | awk -F'\t' '{ sum += $1; rec[NR] = $1 "\t" $2 } END {
       for (i = 1; i <= NR; i++) { split(rec[i], d, "\t");
         p = (sum > 0) ? d[1] * 100 / sum : 0; printf "%s(%.0f%%) ", d[2], p } print "" }')"
printf -- '- 主要语言: %s\n' "${lang_field:-未知}"
printf -- '- 代码量: %s 行\n' "$total_lines"

# 4) commit 数 + 时间跨度（仅 git 仓库）
if git_repo; then
  commit_count=$(git rev-list --count HEAD 2>/dev/null || echo 0)
  if [ "${commit_count:-0}" = "0" ]; then
    printf -- '- commit: 无 commit\n'
  else
    first_date=$(git log --reverse --format='%ad' --date=short 2>/dev/null | head -1)
    last_date=$(git log -1 --format='%ad' --date=short 2>/dev/null)
    printf -- '- commit: %s · 时间跨度: %s → %s\n' \
      "$commit_count" "${first_date:-?}" "${last_date:-?}"
  fi
else
  printf -- '- commit: 非 git 仓库（无 commit 信息）\n'
fi

# 5) 贡献者数（仅 git 仓库）
if git_repo; then
  contribs=$(git shortlog -sn HEAD 2>/dev/null | wc -l | tr -dc '0-9')
  # 某些环境下 shortlog 可能返回空/0，兜底用 git log 去重作者计数
  if [ -z "$contribs" ] || [ "$contribs" = "0" ]; then
    contribs=$(git log --format='%an' 2>/dev/null | sort -u | wc -l | tr -dc '0-9')
  fi
  printf -- '- 贡献者: %s\n' "${contribs:-?}"
fi

# 6) 工程设施探测（✓=存在 ✗=未发现）
ci=✗; docker=✗; tests=✗; lint=✗
has .github/workflows && ci=✓
{ has Dockerfile || has docker-compose.yml || has docker-compose.yaml; } && docker=✓
{ has tests || has test || has __tests__ || has spec; } && tests=✓
{ has .eslintrc.json || has .eslintrc.js || has .eslintrc.yml || has .eslintrc \
  || has .prettierrc || has .rubocop.yml || has .stylelintrc \
  || has ruff.toml || has .flake8; } && lint=✓
printf -- '- 工程设施: CI(%s) Docker(%s) tests(%s) lint(%s)\n' "$ci" "$docker" "$tests" "$lint"

# 7) 依赖清单（用 awk 解析 package.json，跟踪 {} 块深度，仅从
#    dependencies/devDependencies/optionalDependencies/peerDependencies 块内提取依赖名，
#    避免把 scripts 等其它块的内容误报为依赖；其余清单文件仅报告路径由 Claude 解读）
deps=""
if has package.json; then
  deps=$(awk '
    function tok(c) { nt++; ttype[nt] = c }
    {
      line = $0; L = length(line)
      for (i = 1; i <= L; i++) {
        c = substr(line, i, 1)
        if (in_str) {
          if (esc) { tval[nt] = tval[nt] c; esc = 0; continue }
          if (c == "\\") { esc = 1; continue }
          if (c == "\"") { in_str = 0; continue }
          tval[nt] = tval[nt] c; continue
        }
        if (c == "\"") { in_str = 1; tok("S"); tval[nt] = ""; continue }
        if (c == "{") { tok("{"); continue }
        if (c == "}") { tok("}"); continue }
        if (c == ":") { tok(":"); continue }
      }
    }
    END {
      depblk["dependencies"] = 1; depblk["devDependencies"] = 1
      depblk["optionalDependencies"] = 1; depblk["peerDependencies"] = 1
      depth = 0; in_dep = 0; dep_depth = 0; enter_dep = 0
      for (k = 1; k <= nt; k++) {
        tt = ttype[k]
        if (tt == "{") {
          depth++
          if (enter_dep) { in_dep = 1; dep_depth = depth; enter_dep = 0 }
        } else if (tt == "}") {
          if (in_dep && depth == dep_depth) in_dep = 0
          depth--
        } else if (tt == "S") {
          if ((k < nt) && ttype[k + 1] == ":") {
            v = tval[k]
            if (v in depblk) enter_dep = 1
            else if (in_dep && depth == dep_depth) print v
          }
        }
      }
    }
  ' package.json 2>/dev/null | tr '\n' ' ')
fi
dep_files=""
for df in requirements.txt pom.xml build.gradle build.gradle.kts go.mod Cargo.toml Gemfile composer.json; do
  has "$df" && dep_files="$dep_files $df"
done
printf -- '- 依赖: %s%s\n' "$deps" "$([ -n "$dep_files" ] && echo "· 清单文件:$dep_files")"

# 8) 目录结构（顶层目录，排除噪声，去重；复用已缓存的文件清单）
printf -- '- 目录结构:\n'
printf '%s\n' "$FILES" | awk -F/ 'NF>=2 { print $1 } NF==1 { print "(根级文件)" }' \
  | sort -u | head -30 | while IFS= read -r d; do printf '    - %s\n' "$d"; done
