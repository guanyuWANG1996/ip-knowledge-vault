#!/usr/bin/env bash
# 04-qmd-cli.sh —— QMD CLI 安装（语义检索引擎）
#
# 策略：bun 优先（更快），降级 npm
# 包名：@tobilu/qmd
#
# 已知坑：
#   1) macOS 上 .pkg 装 Node + 用户改过 prefix 时，npm 偶发不在 prefix/bin/
#      下建软链 —— 包文件本身解出来了，但 PATH 找不到 qmd。
#      解法：装完后若 PATH 找不到 qmd，主动去 npm root -g 找二进制，找到就
#      手动建软链 + 持久化 PATH 到 shell env 文件。
#   2) bun 全局 bin（~/.bun/bin）的 PATH 由 03-bun.sh 持久化；这里不重复。
#   3) macOS GUI 应用（Obsidian/Claudian/VSCode 从 Dock 启动等）的 PATH
#      由 macOS Launch Services 决定（来自 /etc/paths + /etc/paths.d/*），
#      **不读用户的 ~/.zshenv**。即使把 ~/.npm-global/bin 写进了 zshenv，
#      Claudian 启动 AI 子进程时还是读不到——典型表现："终端 qmd --version
#      通、Claudian 里说 qmd CLI 未安装"。
#      解法：把 qmd 同时软链到 ~/.local/bin/qmd（XDG 标准，多数 shell rc /
#      Homebrew 启动器都会自动加进 PATH，且对 GUI 进程通常可见），让 GUI
#      启动的 shell 子进程也能找到。
#
# 退出码：0 = 已就位；1 = 安装失败

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "04 QMD CLI"

# GUI fallback 软链由 lib.sh::ensure_gui_fallback_symlink 提供
# 在脚本所有"qmd 已可用"的退出路径前调用，保证 ~/.local/bin/qmd 软链存在
# 设计目的见文件头注释【已知坑 3】

# === 1. 自检 ===
if command -v qmd &>/dev/null; then
  ok "QMD CLI 已就位（$(qmd --version 2>/dev/null || echo 'version unknown')）"
  ensure_gui_fallback_symlink qmd
  exit 0
fi

# === 2. 选择包管理器 ===
USED_MANAGER=""
if command -v bun &>/dev/null; then
  USED_MANAGER="bun"
elif command -v npm &>/dev/null; then
  USED_MANAGER="npm"
else
  err "Bun 和 npm 都不可用——03-bun.sh 应该装上 Bun，请检查上一步是否成功"
  exit 1
fi

info "开始用 $USED_MANAGER 安装 @tobilu/qmd（首次约 30-60 秒）..."

# === 3. 安装 ===
if [[ "$USED_MANAGER" == "bun" ]]; then
  bun install -g @tobilu/qmd
else
  npm install -g @tobilu/qmd
fi

# === 4. 装完一次自检 ===
if command -v qmd &>/dev/null; then
  ok "QMD CLI 安装完成（$(qmd --version 2>/dev/null || echo 'version unknown')）"
  ensure_gui_fallback_symlink qmd
  exit 0
fi

# === 5. PATH 找不到 → 启动 fallback ===
warn "$USED_MANAGER 装包后 PATH 中暂未找到 qmd，启动 fallback 自动修复 ..."

QMD_BIN=""
GLOBAL_BIN_DIR=""

if [[ "$USED_MANAGER" == "npm" ]]; then
  # npm root -g 给的是 lib/node_modules 路径；prefix/bin 才是 PATH 入口
  npm_root="$(npm root -g 2>/dev/null || echo '')"
  npm_prefix="$(npm config get prefix 2>/dev/null || echo '')"

  candidate_bin="$npm_root/@tobilu/qmd/bin/qmd"
  if [[ -f "$candidate_bin" ]]; then
    QMD_BIN="$candidate_bin"
    GLOBAL_BIN_DIR="$npm_prefix/bin"
  fi
else
  # bun: ~/.bun/install/global/node_modules/@tobilu/qmd/bin/qmd → 软链在 ~/.bun/bin
  bun_root="${BUN_INSTALL:-$HOME/.bun}"
  candidate_bin="$bun_root/install/global/node_modules/@tobilu/qmd/bin/qmd"
  if [[ -f "$candidate_bin" ]]; then
    QMD_BIN="$candidate_bin"
    GLOBAL_BIN_DIR="$bun_root/bin"
  fi
fi

if [[ -z "$QMD_BIN" ]]; then
  err "QMD CLI 安装异常：$USED_MANAGER 装完后既不在 PATH，也找不到二进制"
  err "请手动诊断："
  if [[ "$USED_MANAGER" == "npm" ]]; then
    err "  ls \"\$(npm root -g)/@tobilu/qmd/bin/\""
    err "  npm install -g @tobilu/qmd --verbose 2>&1 | tail -30"
  else
    err "  ls \"\${BUN_INSTALL:-\$HOME/.bun}/install/global/node_modules/@tobilu/qmd/bin/\""
  fi
  exit 1
fi

info "找到二进制：$QMD_BIN"
info "目标软链目录：$GLOBAL_BIN_DIR"

# 5.1 兜底权限
chmod +x "$QMD_BIN" 2>/dev/null || true

# 5.2 建软链
mkdir -p "$GLOBAL_BIN_DIR"
ln -sf "$QMD_BIN" "$GLOBAL_BIN_DIR/qmd"
ok "已建软链 $GLOBAL_BIN_DIR/qmd → $QMD_BIN"

# 5.3 当前 shell 立刻 export，让本次 setup 后续脚本（05/06）能用
export PATH="$GLOBAL_BIN_DIR:$PATH"

# 5.4 持久化到 shell env 文件（AI 的非交互 shell 也得能用）
#     bun 的 PATH 由 03-bun.sh 已经写过，这里只补 npm 路径
if [[ "$USED_MANAGER" == "npm" ]]; then
  append_to_env \
    "NPM_GLOBAL_BIN_PATH" \
    "# npm 全局 bin（QMD CLI 等全局 npm 包的入口；setup 自动写入）
export PATH=\"$GLOBAL_BIN_DIR:\$PATH\""
  ok "已持久化 PATH 到 shell env 文件"
fi

# === 6. 二次自检 ===
if ! command -v qmd &>/dev/null; then
  err "fallback 修复后 PATH 仍找不到 qmd（异常）"
  err "请手动跑：$QMD_BIN --version"
  err "若该命令能输出版本号，请关掉再开新终端后重试本步骤"
  exit 1
fi

ok "QMD CLI 安装完成（$(qmd --version 2>/dev/null || echo 'version unknown')）—— 已自动修复 npm 软链"
ensure_gui_fallback_symlink qmd
