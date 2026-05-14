#!/usr/bin/env bash
# 05-shell-env.sh —— 持久化 QMD 嵌入模型环境变量
#
# 必须在 06-qmd-index.sh 之前跑：
#   .mcp.json 只对 MCP server 进程生效；qmd CLI（embed/update/status）走普通 shell
#   读环境变量。两边模型不一致 → CLI 写 768 维表 + MCP 生成 1024 维 query → "Dimension mismatch"
#
# 持久化目标见 lib.sh::detect_shell_env（zsh → ~/.zshenv，所有进程类型必读）。
#
# 写入两个变量：
#   QMD_EMBED_MODEL    = Qwen3-Embedding-0.6B（中文向量模型，1024 维）
#   QMD_GENERATE_MODEL = file:///dev/null（禁用 query expansion，中文场景实测跑偏）
#
# 退出码：0 = 已就位或新写入成功；1 = env 文件不可写

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "05 QMD 模型环境变量持久化"

EXPECTED_EMBED="hf:Qwen/Qwen3-Embedding-0.6B-GGUF/Qwen3-Embedding-0.6B-Q8_0.gguf"
EXPECTED_GEN="file:///dev/null"
ENV_FILE="$(detect_shell_env)"

shell_name="$(basename "${SHELL:-/bin/zsh}")"

info "目标 env 文件：$ENV_FILE （所有进程类型都读）"

# === 通用：按 shell 类型生成单行 export ===
make_export_line() {
  local var="$1" val="$2"
  if [[ "$shell_name" == "fish" ]]; then
    echo "set -x $var \"$val\""
  else
    echo "export $var=\"$val\""
  fi
}

written_any=0

# === 1. QMD_EMBED_MODEL ===
if grep -Fq "QMD_EMBED_MODEL" "$ENV_FILE" 2>/dev/null; then
  ok "QMD_EMBED_MODEL 已在 $ENV_FILE 中"
else
  info "写入 QMD_EMBED_MODEL 到 $ENV_FILE ..."
  line=$(make_export_line "QMD_EMBED_MODEL" "$EXPECTED_EMBED")
  block="# QMD 中文嵌入模型（与 .mcp.json 对齐，避免维度不匹配）
$line"
  append_to_env "QMD_EMBED_MODEL" "$block" || { err "写入失败"; exit 1; }
  ok "已写入 QMD_EMBED_MODEL"
  written_any=1
fi

# === 2. QMD_GENERATE_MODEL ===
if grep -Fq "QMD_GENERATE_MODEL" "$ENV_FILE" 2>/dev/null; then
  ok "QMD_GENERATE_MODEL 已在 $ENV_FILE 中"
else
  info "写入 QMD_GENERATE_MODEL 到 $ENV_FILE ..."
  line=$(make_export_line "QMD_GENERATE_MODEL" "$EXPECTED_GEN")
  block="# 禁用 query expansion（中文场景实测系统性跑偏）
$line"
  append_to_env "QMD_GENERATE_MODEL" "$block" || { err "写入失败"; exit 1; }
  ok "已写入 QMD_GENERATE_MODEL"
  written_any=1
fi

# === 3. 当前 shell 也 export，让 06-qmd-index.sh 立刻能读到 ===
export QMD_EMBED_MODEL="$EXPECTED_EMBED"
export QMD_GENERATE_MODEL="$EXPECTED_GEN"

# === 4. 自验证：模拟 AI 的 Bash tool 启动一次 zsh -c，确认能拿到 env ===
if [[ "$shell_name" == "zsh" ]]; then
  info "自验证：模拟非交互 zsh 进程能否读到环境变量 ..."
  result=$(zsh -c 'echo "${QMD_EMBED_MODEL:-MISSING}"' 2>&1)
  if [[ "$result" == "$EXPECTED_EMBED" ]]; then
    ok "自验证通过：non-interactive zsh 能正确读到 QMD_EMBED_MODEL"
  else
    warn "自验证未通过：non-interactive zsh 读到 = '$result'"
    warn "  → 请检查 $ENV_FILE 是否真的被写入；首次写入需关掉再开新终端才生效"
  fi
fi

if (( written_any )); then
  ok "新启动的 shell 进程会自动加载；本次 setup 已临时 export"
else
  ok "环境变量已就位"
fi
