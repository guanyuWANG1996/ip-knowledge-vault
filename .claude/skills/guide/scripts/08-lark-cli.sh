#!/usr/bin/env bash
# 08-lark-cli.sh —— @larksuite/cli + 配套 Skills 安装
#
# 作用范围：
#   - 装 lark-cli 命令本体（提供 lark-cli docs / drive / wiki 等子命令）
#   - 装 lark-cli 的 Skills 包（提供 AI 用的 schema / 操作手册）
#   - 不做认证（config init / auth login）—— 由 lark-shared skill 在用户首次用时按需引导
#
# 使用场景：
#   - 主 setup 一并装上，便于用户后续随时说"导入飞书文档"等
#   - 飞书认证流程见 [[使用指南/飞书集成指南]]
#
# 已知坑：
#   GUI fallback —— macOS GUI 应用（Obsidian/Claudian/VSCode 从 Dock 启动等）的
#   PATH 由 Launch Services 决定，不读 ~/.zshenv。lark-cli 装在 ~/.npm-global/bin/
#   时，**Claudian 的 Bash 工具找不到它**，飞书相关 skill 全废。
#   解法：装完后建 ~/.local/bin/lark-cli 软链作为 GUI fallback（详见 lib.sh）。
#   2026-05 新用户 setup 真实事故就栽在这里。
#
# 退出码：0 = 已就位；1 = 安装失败

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "08 飞书 CLI（lark-cli + Skills）"

# === 1. 自检 ===
if command -v lark-cli &>/dev/null; then
  ok "lark-cli 已就位（$(lark-cli --version 2>&1 | head -1)）"
  ensure_gui_fallback_symlink lark-cli
  exit 0
fi

# === 2. 安装 CLI 本体 ===
info "开始安装 @larksuite/cli ..."

if command -v bun &>/dev/null; then
  bun install -g @larksuite/cli
elif command -v npm &>/dev/null; then
  npm install -g @larksuite/cli
else
  err "Bun 和 npm 都不可用，无法装 @larksuite/cli"
  exit 1
fi

if ! command -v lark-cli &>/dev/null; then
  err "lark-cli 安装后仍未在 PATH 中找到"
  exit 1
fi
ok "lark-cli 安装完成（$(lark-cli --version 2>&1 | head -1)）"
ensure_gui_fallback_symlink lark-cli

# === 3. 安装配套 Skills ===
info "安装 lark-cli 配套 Skills（AI 用的操作手册）..."
if command -v npx &>/dev/null; then
  npx -y skills add larksuite/cli -g -y 2>&1 | tail -10 || \
    warn "Skills 安装返回非 0，但通常不影响 CLI 使用"
else
  warn "npx 不可用，跳过 Skills 安装。手动跑：npx skills add larksuite/cli -g -y"
fi

# === 4. 完成提示 ===
ok "lark-cli 主体安装完成"
echo ""
info "认证流程未自动执行——首次用飞书功能时跟我说\"配置飞书\"，我会引导你完成："
info "  1. 飞书开发者后台创建应用 → 拿到 appId / appSecret"
info "  2. 把 appId / appSecret 发给我（在 chat 里），我用 stdin 安全方式调 config init"
info "  3. 按需引导 lark-cli auth login --scope <...>"
info ""
info "完整说明见 [[使用指南/飞书集成指南]]"
