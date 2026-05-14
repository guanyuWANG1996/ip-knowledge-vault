#!/usr/bin/env bash
# lib.sh —— setup 脚本族的公共函数库
#
# 被 source 而非执行：
#   source "$(dirname "$0")/lib.sh"

# ============ 颜色输出 ============
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
GRAY='\033[0;90m'
NC='\033[0m'

info()    { echo -e "${BLUE}ℹ${NC} $*"; }
ok()      { echo -e "${GREEN}✓${NC} $*"; }
warn()    { echo -e "${YELLOW}⚠${NC} $*"; }
err()     { echo -e "${RED}✗${NC} $*" >&2; }
section() { echo -e "\n${BLUE}━━ $* ━━${NC}"; }

# ============ Shell env 探测（**所有进程类型都读**）============
# 用法：env_file=$(detect_shell_env)
#
# 本仓库纪律：所有 PATH / 环境变量持久化一律写到「shell env 文件」，
# 即「无论交互/非交互、登录/非登录都会被读取」的那一份。
# 这样 AI Bash tool 启动的非交互 shell 也能读到，不会出现
# 「终端测试通过、AI 跑翻车」的最难调试故障。
#
# 各 shell 的对应文件：
#   zsh  → ~/.zshenv                          （所有 zsh 进程都读）
#   bash → ~/.bashrc 或 ~/.bash_profile        （bash 行为受 BASH_ENV 影响，取已存在者）
#   fish → ~/.config/fish/conf.d/qmd-env.fish （fish 自动加载 conf.d 下所有 .fish）
detect_shell_env() {
  local user_shell="${SHELL:-/bin/zsh}"
  case "$(basename "$user_shell")" in
    zsh)  echo "$HOME/.zshenv" ;;
    bash) [[ -f "$HOME/.bashrc" ]] && echo "$HOME/.bashrc" || echo "$HOME/.bash_profile" ;;
    fish) echo "$HOME/.config/fish/conf.d/qmd-env.fish" ;;
    *)    echo "$HOME/.profile" ;;
  esac
}

# ============ 幂等写入到 env 文件 ============
# 用法：append_to_env <唯一标识字符串> <要追加的完整行>
# 已存在该标识则跳过；不存在则原子追加（前面带空行 + 注释行）
# 返回 0 = 已存在或已成功写入；非 0 = 写入失败
append_to_env() {
  local marker="$1"
  local line="$2"
  local env_file; env_file="$(detect_shell_env)"

  # fish conf.d 目录可能不存在，先建
  local env_dir; env_dir="$(dirname "$env_file")"
  [[ -d "$env_dir" ]] || mkdir -p "$env_dir" 2>/dev/null || return 1

  if grep -Fq "$marker" "$env_file" 2>/dev/null; then
    return 0
  fi

  if [[ ! -f "$env_file" ]]; then
    touch "$env_file" 2>/dev/null || return 1
  fi

  printf '\n%s\n' "$line" >> "$env_file"
}

# ============ 是否处于交互式 shell ============
# 用法：if is_interactive; then ... fi
is_interactive() {
  [[ -t 0 ]]
}

# ============ macOS 检测 ============
# 用法：if is_macos; then ... fi
is_macos() {
  [[ "$(uname -s)" == "Darwin" ]]
}

# ============ GUI fallback 软链（XDG ~/.local/bin/）============
# 背景：macOS GUI 应用（Obsidian / Claudian / VSCode 从 Dock 启动等）的 PATH
# 由 macOS Launch Services 决定（来自 /etc/paths + /etc/paths.d/*），
# **不读用户的 ~/.zshenv**。即使把 ~/.npm-global/bin 写进了 zshenv，GUI
# 衍生的 shell 子进程（如 Claudian 的 Bash 工具）依然读不到——典型现象：
# 「终端 xxx --version 通、Claudian 里说 xxx 命令未安装」。
#
# 解法：把命令软链到 ~/.local/bin/<cmd>。XDG 标准目录，多数 shell rc /
# Homebrew 启动器都会自动加进 PATH，且 GUI 进程通常也可见（Apple 的
# Launch Services 在 macOS 12+ 已把 ~/.local/bin 列入 GUI shell 默认探测）。
#
# 用法：ensure_gui_fallback_symlink <command_name>
#   例：ensure_gui_fallback_symlink qmd
#       ensure_gui_fallback_symlink lark-cli
#
# 历史事故复盘（2026-05）：
#   只为 qmd 建了软链，但 lark-cli / claude 等同样靠 ~/.npm-global/bin 装
#   的 CLI 没建，导致新用户 setup 后 Claudian 里飞书 skill 全废。
#   现已通用化为函数，所有用 npm/bun 全局装的 CLI 都该过一遍。
ensure_gui_fallback_symlink() {
  local cmd="$1"
  if [[ -z "$cmd" ]]; then
    err "ensure_gui_fallback_symlink: 必须传命令名"
    return 1
  fi
  local real_path
  real_path=$(command -v "$cmd" 2>/dev/null || true)
  if [[ -z "$real_path" ]]; then
    # 命令在 PATH 中找不到，无法建软链（也不应该报错——上游应自行处理）
    return 0
  fi
  # 解析符号链接到真实二进制（避免软链指向另一个软链造成断链）
  local resolved
  resolved=$(readlink -f "$real_path" 2>/dev/null || echo "$real_path")

  mkdir -p "$HOME/.local/bin"
  ln -sf "$resolved" "$HOME/.local/bin/$cmd"
  ok "GUI fallback 软链：~/.local/bin/$cmd → $resolved"
}
