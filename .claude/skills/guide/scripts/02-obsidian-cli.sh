#!/usr/bin/env bash
# 02-obsidian-cli.sh —— Obsidian CLI 验证 + PATH 兜底
#
# 前提：用户已在 Obsidian (v1.12+) 设置中启用 "Command line interface"
# 本脚本只做：
#   1. 检测 obsidian 命令可用且能响应（即 Obsidian 自家 CLI，不是同名其他工具）
#   2. 不可用时尝试把 /Applications/Obsidian.app/Contents/MacOS 加进 PATH
#   3. 仍不可用 → 退出非 0，提示用户去启用开关
#
# 退出码：0 = 已就位；1 = 用户需手动启用 CLI 开关

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "02 Obsidian CLI"

# === 共享检测函数 ===
# 注意：Obsidian 1.12+ CLI 是 Electron 包装，冷启动 >10s 才输出，
# 不能用 `obsidian --version` / `obsidian help` 等方式探测——一定挂死。
# 改用 PATH + 路径来源校验：
#   1. command -v obsidian 能找到
#   2. 路径含 "Obsidian"（避免误判同名工具）
check_obsidian_cli() {
  local p
  p=$(command -v obsidian 2>/dev/null) || return 1
  [[ "$p" == *[Oo]bsidian* ]]
}

# === 1. 自检 ===
if check_obsidian_cli; then
  ok "Obsidian CLI 已就位"
  exit 0
fi

# === 2. 兜底：尝试加 PATH（macOS） ===
if is_macos; then
  APP_BIN_DIR="/Applications/Obsidian.app/Contents/MacOS"

  if [[ -d "$APP_BIN_DIR" ]]; then
    info "Obsidian 应用已装但 obsidian 命令不在 PATH，尝试自动配置..."
    export PATH="$APP_BIN_DIR:$PATH"

    if check_obsidian_cli; then
      append_to_env \
        "Obsidian.app/Contents/MacOS" \
        "# Obsidian CLI（应用本体内置 1.12+）
export PATH=\"$APP_BIN_DIR:\$PATH\""
      ok "已把 $APP_BIN_DIR 写入 shell env 文件（zsh: ~/.zshenv），所有 shell 进程都会读"
      ok "Obsidian CLI 已就位"
      exit 0
    fi
  fi
fi

# === 3. 兜底失败：用户需手动启用 ===
err "Obsidian CLI 未就位，无法自动恢复"
err ""
err "请按以下步骤检查（详见 [[使用指南/快速开始]] A3）："
err "  1. Obsidian 版本 ≥ 1.12.0（菜单 → About 检查；不够请升级）"
err "  2. Obsidian 设置 → General → 启用 \"Command line interface\""
err "  3. 启用时弹出的引导面板里点 \"Register\" 完成 PATH 注册"
err ""
err "完成后跟我说 \"obsidian cli 装好了\"，我重新检测。"
exit 1
