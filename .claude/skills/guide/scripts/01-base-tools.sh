#!/usr/bin/env bash
# 01-base-tools.sh —— 系统级基础工具检测 + 兜底安装
#
# 检测：python3 / sqlite3 / curl
#   - python3：feedback-pool.py / feishu_fetch.py / qmd-session-start.sh hook 所需
#   - sqlite3：QMD 索引数据库 + 维度校验所需
#   - curl：03-bun.sh 装 Bun 所需
#
# 缺失策略（macOS）：
#   1. 没有 brew → 静默装 brew（一行 curl 脚本）
#   2. 用 brew 补齐缺失工具
#   3. 仍失败 → 退出非 0
#
# 退出码：0 = 全部就位；1 = 致命缺失

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "01 基础系统工具检测"

# === 1. 自检 ===
missing=()
command -v python3 &>/dev/null || missing+=("python3")
command -v sqlite3 &>/dev/null || missing+=("sqlite")
command -v curl    &>/dev/null || missing+=("curl")

if (( ${#missing[@]} == 0 )); then
  ok "python3 / sqlite3 / curl 已就位"
  exit 0
fi

info "缺失：${missing[*]}"

# === 2. 仅支持 macOS / Linux ===
if ! is_macos && [[ "$(uname -s)" != "Linux" ]]; then
  err "当前系统不支持自动安装：$(uname -s)"
  err "请手动安装：${missing[*]}"
  exit 1
fi

# === 3. 确保 brew 可用（macOS） ===
if is_macos; then
  if ! command -v brew &>/dev/null; then
    info "未检测到 Homebrew，开始安装（首次约 2-5 分钟）..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" </dev/null

    # Apple Silicon 装完 brew 后需把 /opt/homebrew/bin 加到 PATH
    if [[ -x /opt/homebrew/bin/brew ]]; then
      export PATH="/opt/homebrew/bin:$PATH"
      append_to_env \
        "/opt/homebrew/bin/brew shellenv" \
        '# Homebrew (Apple Silicon) —— AI Bash tool 等非交互 shell 也得能找到 brew
eval "$(/opt/homebrew/bin/brew shellenv)"'
    elif [[ -x /usr/local/bin/brew ]]; then
      export PATH="/usr/local/bin:$PATH"
    fi
  fi

  if ! command -v brew &>/dev/null; then
    err "Homebrew 安装后仍未在 PATH 中找到，请手动检查"
    exit 1
  fi
  ok "Homebrew 已就位（$(brew --version | head -1)）"
fi

# === 4. 补齐缺失工具 ===
for tool in "${missing[@]}"; do
  info "安装 $tool ..."
  if is_macos; then
    brew install "$tool" </dev/null
  else
    # Linux：apt / yum / 视发行版
    if command -v apt-get &>/dev/null; then
      sudo apt-get install -y "$tool"
    elif command -v yum &>/dev/null; then
      sudo yum install -y "$tool"
    else
      err "未识别的 Linux 包管理器，请手动安装 $tool"
      exit 1
    fi
  fi
done

# === 5. 二次自检 ===
still_missing=()
command -v python3 &>/dev/null || still_missing+=("python3")
command -v sqlite3 &>/dev/null || still_missing+=("sqlite3")
command -v curl    &>/dev/null || still_missing+=("curl")

if (( ${#still_missing[@]} > 0 )); then
  err "安装后仍缺失：${still_missing[*]}"
  err "请手动检查后重试"
  exit 1
fi

ok "python3 / sqlite3 / curl 已全部就位"
