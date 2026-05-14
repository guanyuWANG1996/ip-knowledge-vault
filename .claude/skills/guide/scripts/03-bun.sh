#!/usr/bin/env bash
# 03-bun.sh —— Bun 安装（QMD CLI 的运行底座）
#
# 策略：bun 或 node 任一已装即视为就位（QMD 既支持 bun 也支持 node）
# 缺失时静默装 Bun（更轻量、无需 sudo、官方一键脚本）
#
# 退出码：0 = 已就位；1 = 安装失败

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "03 Bun / Node 运行环境"

# === 1. 自检 ===
if command -v bun &>/dev/null; then
  ok "Bun 已就位（$(bun --version)）"
  exit 0
fi

if command -v node &>/dev/null; then
  ok "Node 已就位（$(node --version)），跳过 Bun 安装"
  exit 0
fi

# === 2. 安装 Bun ===
info "未检测到 Bun / Node，开始安装 Bun（约 30 秒）..."
curl -fsSL https://bun.sh/install | bash

# 加进当前 shell PATH，让后续脚本能用
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# bun.sh 安装脚本通常会自动写 rc，这里兜底持久化到 shell env 文件
# （AI Bash tool 等非交互 shell 也得能跑 bun，QMD CLI 依赖）
append_to_env \
  "BUN_INSTALL" \
  "# Bun
export BUN_INSTALL=\"\$HOME/.bun\"
export PATH=\"\$BUN_INSTALL/bin:\$PATH\""

# === 3. 二次自检 ===
if ! command -v bun &>/dev/null; then
  err "Bun 安装后仍未在 PATH 中找到"
  err "请手动重启终端后重试，或访问 https://bun.sh 手动安装"
  exit 1
fi

ok "Bun 安装完成（$(bun --version)）"
