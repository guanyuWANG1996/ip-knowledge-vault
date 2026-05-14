#!/usr/bin/env bash
# 07-verify-hook.sh —— SessionStart hook 链路验证
#
# 验证方式：直接执行 hook 脚本，用 python3 解析 stdout 验证：
#   1. 是合法 JSON
#   2. 含 hookSpecificOutput.hookEventName = "SessionStart"
#   3. additionalContext 字段非空
#
# 这比"看 last-run.log"靠谱——log 只能证明 hook 跑过，证明不了输出格式正确
#
# 退出码：0 = hook 输出格式正确；1 = 失败

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "07 SessionStart hook 验证"

HOOK_SCRIPT=".claude/hooks/qmd-session-start.sh"

# === 0. 文件存在性 ===
if [[ ! -f "$HOOK_SCRIPT" ]]; then
  err "找不到 $HOOK_SCRIPT"
  err "vault 文件可能不完整，请确认从完整 vault 解压/克隆"
  exit 1
fi

# === 1. 跑一次 hook ===
info "执行 $HOOK_SCRIPT 验证输出格式..."
hook_output=$(bash "$HOOK_SCRIPT" 2>&1) || {
  err "hook 脚本执行失败："
  echo "$hook_output" | head -20
  exit 1
}

# === 2. python3 解析 JSON ===
parse_result=$(python3 -c "
import json, sys
try:
    data = json.loads(sys.stdin.read())
except Exception as e:
    print(f'INVALID_JSON: {e}')
    sys.exit(1)

hsi = data.get('hookSpecificOutput')
if not hsi:
    print('MISSING_FIELD: hookSpecificOutput')
    sys.exit(1)

if hsi.get('hookEventName') != 'SessionStart':
    print(f'WRONG_EVENT: {hsi.get(\"hookEventName\")}')
    sys.exit(1)

ctx = hsi.get('additionalContext', '')
if not ctx:
    print('EMPTY_CONTEXT')
    sys.exit(1)

print(f'OK length={len(ctx)}')
" <<< "$hook_output" 2>&1) || {
  err "hook 输出 JSON 解析失败：$parse_result"
  err "原始输出（前 20 行）："
  echo "$hook_output" | head -20
  exit 1
}

ok "hook JSON 输出合法（$parse_result）"
ok "SessionStart 链路就绪——下次新会话 AI 能拿到 QMD 索引状态"

# === 3. 提示用户 ===
echo ""
info "说明：hook 跑通 ≠ Claudian 已加载 .mcp.json"
info "首次打开 vault 时 Claudian 可能弹窗询问是否信任 MCP server，请点 Yes"
