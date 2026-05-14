#!/usr/bin/env bash
# 09-verify-setup.sh —— 初始化完整性验收（客观 checklist）
#
# 设计目的：
#   把"setup 是否完成"从 AI 主观汇报转成客观可重复的检查。
#   AI 在 §3 最终汇报前必须跑本脚本，看到全 ✓ 才允许给"完成"汇报。
#   用户任何时候想验证"我的环境是不是真的好了"都可以独立跑。
#
# 检查 8 个维度：
#   1. 基础工具链   (node / qmd / claude / obsidian / lark-cli)
#   2. 环境变量持久化（zsh 子进程能否读到 QMD_EMBED_MODEL）
#   3. 嵌入模型缓存
#   4. 排序模型缓存
#   5. 索引向量维度（必须 1024）
#   6. 索引内容（docs / vectors 数 > 0）
#   7. Collection 接入（4 个常驻 + N 个项目）
#   8. GUI fallback 软链（~/.local/bin/qmd、~/.local/bin/lark-cli，让 Claudian 等 GUI 应用也能找到）
#
# 退出码：0 = 全部就绪；1 = 至少一项失败（带修复指引）
#
# **重要：本脚本必须由用户在 macOS 自带"终端"里亲自运行，AI 不应在 Claudian
# 里直接 invoke。** 原因：Claudian 的 Bash 工具是非交互式 GUI 派生 shell，
# 它的 PATH 来自 macOS Launch Services（不读 ~/.zshenv），会出现「终端跑全 ✓、
# Claudian 跑一堆 ✗」的假阳性。脚本会在检测到非交互 shell 时显式警告。

set -uo pipefail
source "$(dirname "$0")/lib.sh"

# ============ 非交互式 shell 自检 ============
# 历史事故（2026-05）：AI 在 Claudian 里自己跑这个脚本，因为 GUI shell 的 PATH
# 不包含 ~/.npm-global/bin，lark-cli / claude 都 ✗，AI 错误地把结果当作"用户
# 环境装坏了"，去给用户出诊断指南，浪费用户时间。本检查就是为了拦住这种行为。
if ! [[ -t 0 ]]; then
  echo ""
  echo -e "${YELLOW}⚠ 检测到非交互式 shell（stdin 不是 tty）${NC}"
  echo -e "${YELLOW}  如果你是 AI（Claudian / Cursor 的 Bash 工具等），请立刻停止运行本脚本！${NC}"
  echo -e "${YELLOW}  Claudian Bash 工具的 PATH 来自 macOS Launch Services，不读 ~/.zshenv，${NC}"
  echo -e "${YELLOW}  会产生「终端跑全 ✓、Claudian 跑一堆 ✗」的假阳性。${NC}"
  echo ""
  echo -e "${YELLOW}  正确做法：把这条命令交给用户，让他在 macOS 自带「终端」里运行：${NC}"
  echo -e "${BLUE}    bash ~/Documents/IP知识库/.claude/skills/guide/scripts/09-verify-setup.sh${NC}"
  echo ""
  echo -e "${YELLOW}  本脚本会继续运行，但你不应把它的结果用于 setup 完成判断。${NC}"
  echo ""
fi

EXPECTED_EMBED="hf:Qwen/Qwen3-Embedding-0.6B-GGUF/Qwen3-Embedding-0.6B-Q8_0.gguf"
EXPECTED_GEN="file:///dev/null"
INDEX_DB="$HOME/.cache/qmd/index.sqlite"
MODELS_DIR="$HOME/.cache/qmd/models"

FAIL_COUNT=0
FIXES=()

check() {
  local name="$1" status="$2" detail="$3" fix="${4:-}"
  if [[ "$status" == "ok" ]]; then
    ok "$name —— $detail"
  else
    fail "$name —— $detail"
    FAIL_COUNT=$((FAIL_COUNT + 1))
    [[ -n "$fix" ]] && FIXES+=("[$name] $fix")
  fi
}

fail() { echo -e "${RED}✗${NC} $*"; }

section "09 初始化验收（客观 checklist）"

# === 1. 基础工具链 ===
section "[1/8] 基础工具链"

if command -v node >/dev/null; then
  check "node" "ok" "$(node --version)"
else
  check "node" "fail" "未在 PATH 中" "见 使用指南/快速开始.md A2 装 Node.js"
fi

if command -v qmd >/dev/null; then
  check "qmd" "ok" "$(qmd --version 2>&1)"
else
  check "qmd" "fail" "未在 PATH 中" "重跑 04-qmd-cli.sh"
fi

# Claude Code 接受 npm CLI 或 macOS App 两种形态——任一存在即可
# 背景：Claude Code 2.x 起 Anthropic 把 Claude Code 同时提供为 macOS App 和
# npm CLI（@anthropic-ai/claude-code）。用户可能只装 App 没装 npm 包，此时
# PATH 里没有 claude 命令，但 Claudian 仍可工作——所以不应硬性要求 npm CLI。
if command -v claude >/dev/null; then
  check "claude" "ok" "Claude Code CLI（npm 版）—— $(claude --version 2>&1 | head -1)"
elif [[ -d "/Applications/Claude Code.app" ]] || [[ -d "/Applications/Claude.app" ]]; then
  if [[ -d "/Applications/Claude Code.app" ]]; then
    app_path="/Applications/Claude Code.app"
  else
    app_path="/Applications/Claude.app"
  fi
  app_version=$(defaults read "$app_path/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "version unknown")
  check "claude" "ok" "Claude Code macOS App（$app_version）—— 未装独立 npm CLI，对 Claudian 使用不影响"
else
  check "claude" "fail" "PATH 中无 claude 命令、/Applications/ 下也无 Claude / Claude Code app" \
    "二选一：① npm install -g @anthropic-ai/claude-code（命令行版）② 装 Claude Code macOS App；详见 使用指南/快速开始.md A2"
fi

if command -v obsidian >/dev/null; then
  check "obsidian" "ok" "命令可调用"
else
  check "obsidian" "fail" "未在 PATH 中" "Obsidian 设置 → 关于 → 高级 → 启用「命令行界面」并 Register"
fi

if command -v lark-cli >/dev/null; then
  check "lark-cli" "ok" "$(lark-cli --version 2>&1 | head -1)"
else
  check "lark-cli" "fail" "未在 PATH 中" "重跑 08-lark-cli.sh"
fi

# === 2. 环境变量持久化 ===
section "[2/8] 环境变量持久化"

embed_in_zsh=$(zsh -c 'echo "$QMD_EMBED_MODEL"' 2>/dev/null)
if [[ "$embed_in_zsh" == "$EXPECTED_EMBED" ]]; then
  check "QMD_EMBED_MODEL" "ok" "zsh 子进程读到 Qwen3 ✓"
else
  check "QMD_EMBED_MODEL" "fail" "zsh 子进程读到 = '${embed_in_zsh:-空}'" \
    "重跑 05-shell-env.sh，跑完后关掉再开新终端再跑本脚本"
fi

gen_in_zsh=$(zsh -c 'echo "$QMD_GENERATE_MODEL"' 2>/dev/null)
if [[ "$gen_in_zsh" == "$EXPECTED_GEN" ]]; then
  check "QMD_GENERATE_MODEL" "ok" "已禁用 query expansion"
else
  check "QMD_GENERATE_MODEL" "fail" "zsh 子进程读到 = '${gen_in_zsh:-空}'" \
    "重跑 05-shell-env.sh"
fi

# === 3. 嵌入模型缓存 ===
section "[3/8] 嵌入模型缓存"

embed_file=$(ls "$MODELS_DIR" 2>/dev/null | grep -iE 'embedding' | grep -iv 'gemma' | grep -v '\.etag$' | head -1)
if [[ -n "$embed_file" ]]; then
  size=$(du -h "$MODELS_DIR/$embed_file" 2>/dev/null | cut -f1)
  check "Qwen3-Embedding" "ok" "$embed_file ($size)"
else
  check "Qwen3-Embedding" "fail" "$MODELS_DIR 中找不到 Qwen3 嵌入模型" \
    "重跑 06-qmd-index.sh（确保 huggingface.co 可达，见 使用指南/快速开始.md A5）"
fi

# 顺便检查有没有遗留的 embeddinggemma（错的模型）
gemma_file=$(ls "$MODELS_DIR" 2>/dev/null | grep -iE 'embeddinggemma' | grep -v '\.etag$' | head -1)
if [[ -n "$gemma_file" ]]; then
  warn "检测到遗留的 embeddinggemma 模型（错模型，不应被使用）：$gemma_file"
  warn "这是 qmd 在 QMD_EMBED_MODEL 没生效时下载的 default 模型。"
  warn "如果索引维度（[5/7]）是 1024 → 没影响，可手动删除：rm \"$MODELS_DIR/$gemma_file\"*"
fi

# === 4. 排序模型缓存 ===
section "[4/8] 排序模型缓存"

rerank_file=$(ls "$MODELS_DIR" 2>/dev/null | grep -iE 'reranker' | grep -v '\.etag$' | head -1)
if [[ -n "$rerank_file" ]]; then
  size=$(du -h "$MODELS_DIR/$rerank_file" 2>/dev/null | cut -f1)
  check "Qwen3-Reranker" "ok" "$rerank_file ($size)"
else
  check "Qwen3-Reranker" "fail" "$MODELS_DIR 中找不到 reranker 模型" \
    "终端跑：qmd query \$'lex: 测试\\nvec: 测试' -n 1（首次会下载 ~610MB）"
fi

# === 5. 索引向量维度 ===
section "[5/8] 索引向量维度"

if [[ -f "$INDEX_DB" ]] && command -v sqlite3 >/dev/null; then
  schema=$(sqlite3 "$INDEX_DB" ".schema vectors_vec" 2>/dev/null || echo "")
  dim=$(echo "$schema" | grep -oE 'float\[[0-9]+\]' || echo "")
  case "$dim" in
    "float[1024]")
      check "vec0 维度" "ok" "$dim → Qwen3 嵌入正确"
      ;;
    "float[768]")
      check "vec0 维度" "fail" "$dim → 是 embeddinggemma（错模型）" \
        "QMD_EMBED_MODEL 在 embed 时没生效；解决：先跑 source ~/.zshenv 再跑 06-qmd-index.sh（脚本会自动重建）"
      ;;
    "")
      check "vec0 维度" "fail" "找不到 vectors_vec 表" \
        "索引未建立，重跑 06-qmd-index.sh"
      ;;
    *)
      check "vec0 维度" "fail" "异常维度：$dim" \
        "重跑 06-qmd-index.sh"
      ;;
  esac
else
  check "vec0 维度" "fail" "索引文件不存在或 sqlite3 缺失" \
    "重跑 06-qmd-index.sh"
fi

# === 6. 索引内容 ===
section "[6/8] 索引内容"

if [[ -f "$INDEX_DB" ]] && command -v sqlite3 >/dev/null; then
  doc_count=$(sqlite3 "$INDEX_DB" "SELECT COUNT(*) FROM documents" 2>/dev/null || echo "0")
  vec_count=$(sqlite3 "$INDEX_DB" "SELECT COUNT(*) FROM content_vectors" 2>/dev/null || echo "0")
  if (( doc_count > 0 && vec_count > 0 )); then
    check "索引内容" "ok" "$doc_count docs / $vec_count vectors 已嵌入"
  else
    check "索引内容" "fail" "documents=$doc_count, vectors=$vec_count（应都 > 0）" \
      "重跑 06-qmd-index.sh"
  fi
else
  check "索引内容" "fail" "无法读取索引" "重跑 06-qmd-index.sh"
fi

# === 7. Collection 接入 ===
section "[7/8] Collection 接入"

if command -v qmd >/dev/null; then
  collections=$(qmd collection list 2>/dev/null || echo "")
  required=("对标收集" "知识库" "使用指南" "归档")
  missing=()
  for name in "${required[@]}"; do
    if echo "$collections" | grep -Fq "$name"; then
      ok "[$name] 接入"
    else
      fail "[$name] 未接入"
      missing+=("$name")
    fi
  done
  if (( ${#missing[@]} > 0 )); then
    FAIL_COUNT=$((FAIL_COUNT + ${#missing[@]}))
    FIXES+=("[Collection] 缺失：${missing[*]}；重跑 06-qmd-index.sh")
  fi
  proj_count=$(echo "$collections" | grep -cE '项目_' || echo "0")
  ok "项目 collection: $proj_count 个"
else
  check "Collection" "fail" "qmd 不可用" "见 [1/8] 修复"
  FAIL_COUNT=$((FAIL_COUNT + 1))
fi

# === 8. GUI fallback 软链 ===
# 背景：macOS GUI 应用（Obsidian / Claudian / VSCode 从 Dock 启动等）的 PATH
# 由 Launch Services 决定，不读 ~/.zshenv。即使 ~/.npm-global/bin 写进了
# zshenv，GUI 衍生进程也读不到对应 CLI——典型现象："终端 xxx --version 通、
# Claudian 里说 xxx CLI 未安装"。
#
# 04 和 08 脚本会分别建 ~/.local/bin/qmd 和 ~/.local/bin/lark-cli 作为 GUI fallback；
# 这里验证两者都存在。
section "[8/8] GUI 兼容性（macOS GUI 应用能找到 qmd / lark-cli）"

check_gui_symlink() {
  local cmd="$1" rebuild_script="$2"
  local gui_link="$HOME/.local/bin/$cmd"
  if [[ -L "$gui_link" ]] && [[ -x "$gui_link" ]]; then
    local target
    target=$(readlink "$gui_link" 2>/dev/null || echo "")
    if "$gui_link" --version >/dev/null 2>&1; then
      check "GUI fallback [$cmd]" "ok" "$gui_link → $target （可执行）"
    else
      check "GUI fallback [$cmd]" "fail" "$gui_link 存在但无法执行（断链？）" \
        "重跑 $rebuild_script"
    fi
  elif [[ -e "$gui_link" ]]; then
    check "GUI fallback [$cmd]" "fail" "$gui_link 存在但不是可执行的软链" \
      "rm $gui_link 后重跑 $rebuild_script"
  else
    check "GUI fallback [$cmd]" "fail" "缺失 ~/.local/bin/$cmd（Claudian 等 GUI 应用可能找不到）" \
      "重跑 $rebuild_script（脚本已自动建立此软链）"
  fi
}

check_gui_symlink qmd "04-qmd-cli.sh"
check_gui_symlink lark-cli "08-lark-cli.sh"

# === 总结 ===
section "验收总结"

if (( FAIL_COUNT == 0 )); then
  echo ""
  echo -e "${GREEN}╔══════════════════════════════════════════╗${NC}"
  echo -e "${GREEN}║  ✅  全部就绪，知识库可以正常使用        ║${NC}"
  echo -e "${GREEN}╚══════════════════════════════════════════╝${NC}"
  echo ""
  ok "你可以打开 Claudian 对话窗，跟 AI 说「指南」或「新建项目 XX」"
  exit 0
else
  echo ""
  echo -e "${RED}╔══════════════════════════════════════════╗${NC}"
  echo -e "${RED}║  ✗  发现 $FAIL_COUNT 项问题，setup 未完成              ║${NC}"
  echo -e "${RED}╚══════════════════════════════════════════╝${NC}"
  echo ""
  echo "建议修复路径："
  for fix in "${FIXES[@]}"; do
    echo "  • $fix"
  done
  echo ""
  warn "修复后重跑本脚本验证：bash .claude/skills/guide/scripts/09-verify-setup.sh"
  exit 1
fi
