#!/usr/bin/env bash
# SessionStart hook —— QMD 索引同步检查
#
# 设计原则：
#   1. hook 只做"事实采集"，不做"决策与交互"——决策由 AI 看到 status 后按 qmd-maintain skill 的决策树处理
#   2. 必须无阻塞：qmd 不可用时只输出降级提示，不让会话挂起
#   3. update 必跑（毫秒级，保证 BM25 检索新文档可命中）
#   4. embed 不在 hook 内跑——因为大增量需要询问用户，由 AI 在对话里发起
#
# 输出格式（重要）：必须用 hookSpecificOutput JSON 包裹（Claude Code 2.x 规范），
# 否则 stdout 会被静默吞掉（参考 Claude Code Issue #13650）。

set -u

# ============ 0. 运行日志（用于排查 hook 是否被触发）============
LOG_FILE="$(dirname "$0")/last-run.log"
echo "[$(date '+%Y-%m-%d %H:%M:%S')] qmd-session-start.sh triggered (CLAUDE_PROJECT_DIR=${CLAUDE_PROJECT_DIR:-unset})" >> "$LOG_FILE"

# ============ 1. 加载 vault 内的 QMD 模型环境变量 ============
# .mcp.json 的 env 字段给 MCP 子进程用；hook 跑 qmd CLI 也需要这个变量。
# 不依赖 jq——硬编码兜底（与 .mcp.json 保持同步）。
export QMD_EMBED_MODEL="${QMD_EMBED_MODEL:-hf:Qwen/Qwen3-Embedding-0.6B-GGUF/Qwen3-Embedding-0.6B-Q8_0.gguf}"
# 显式禁用 query expansion（中文场景下系统性跑偏，已实测验证）
# 任何 expand 模式调用会立即报"No model file found"，强制 AI 改用 typed query document
export QMD_GENERATE_MODEL="${QMD_GENERATE_MODEL:-file:///dev/null}"

# ============ 2. 收集报告内容到 PAYLOAD 变量 ============
# 不直接 echo，先聚到 PAYLOAD，最后用 python3 包成 JSON 再输出

if ! command -v qmd &>/dev/null; then
  PAYLOAD=$(cat <<EOF
[QMD] qmd CLI 未安装。
- 检索功能不可用，本次会话所有 QMD 相关检索都将降级到"提示用户手动指定"。
- 如需启用，请跟 AI 说"初始化"触发 guide skill 自动配置（会装 qmd + 配置环境 + 建索引）
EOF
)
else
  # ============ 2.5 项目 collection 双向自动同步（处理"归档/恢复"操作）============
  # 设计语义：
  #   • 用户在 Obsidian / Finder 里把 项目_X 拖到 归档/，下次会话自动失活旧 collection
  #   • 用户把归档项目 mv 回根目录，下次会话自动重新 add（QMD content-addressable，零 embedding 重算）
  # 实现：
  #   A. 扫根目录所有 项目_*/，未注册的自动 add
  #   B. 跑完 update 后清理 Files=0 的项目 collection（系统 collection 豁免）
  # cd 到 vault 根（hook 跑时 cwd 不一定在根目录）
  if [[ -n "${CLAUDE_PROJECT_DIR:-}" && -d "$CLAUDE_PROJECT_DIR" ]]; then
    cd "$CLAUDE_PROJECT_DIR" 2>/dev/null || true
  fi

  # A. 扫根目录新项目，自动 add（捕获恢复归档项目场景）
  if [[ -d "对标收集" && -d "知识库" ]]; then
    # A1. 归档 collection 兜底（老用户首次升级时自动补；后续 06-qmd-index.sh 也是幂等）
    if [[ -d "归档" ]] && ! qmd collection list 2>/dev/null | awk '{print $1}' | grep -Fxq "归档"; then
      qmd collection add "./归档" --name "归档" >/dev/null 2>&1
      qmd context add "qmd://归档" \
        "已结项 IP 项目存档：仍保留可被语义检索作为知识资产沉淀，但日常工作区视觉上从根目录淡出" >/dev/null 2>&1 || true
    fi

    # A2. 扫根目录所有 项目_*/，未注册的自动 add
    shopt -s nullglob
    for dir in 项目_*/; do
      [[ -d "$dir" ]] || continue
      project=$(basename "$dir")
      if ! qmd collection list 2>/dev/null | awk '{print $1}' | grep -Fxq "$project"; then
        qmd collection add "./$project" --name "$project" >/dev/null 2>&1
        qmd context add "qmd://$project" \
          "$project IP 项目：IP 档案 + 偏好档案 + 历史脚本" >/dev/null 2>&1 || true
      fi
    done
    shopt -u nullglob
  fi

  # ============ 3. 增量元数据扫描（毫秒级）============
  update_output=$(qmd update 2>&1)
  update_exit=$?

  # B. 清理空的项目 collection（系统 collection 豁免；归档/知识库/使用指南/对标收集 即使空也保留）
  if [[ $update_exit -eq 0 ]]; then
    qmd collection list 2>/dev/null | awk '
      /^[^[:space:]]/ { name=$1 }
      /Files:[[:space:]]+0$/ { print name }
    ' | while read -r empty_col; do
      case "$empty_col" in
        归档|知识库|使用指南|对标收集) ;;  # 系统 collection 保留
        "") ;;
        *) qmd collection remove "$empty_col" >/dev/null 2>&1 ;;
      esac
    done
  fi

  if [[ $update_exit -ne 0 ]]; then
    PAYLOAD=$(cat <<EOF
[QMD] qmd update 执行失败：
$update_output

本次会话检索可能不包含最新文档。建议在 chat 中手动触发 qmd-maintain skill 排查。
EOF
)
  else
    # ============ 4. 提取关键信号：待 embed 文档数 + 真实 path 列表 ============
    # qmd update 输出末尾形如：
    #   "Run 'qmd embed' to update embeddings (39 unique hashes need vectors)"
    # 不出现该行 → 全部已 embed。该数字是 AI SessionStart 决策树的唯一依据。
    needs_embed=$(echo "$update_output" | grep -oE '\([0-9]+ unique hashes need vectors\)' | grep -oE '[0-9]+' | head -1)
    needs_embed="${needs_embed:-0}"

    # 直接查 sqlite 拿真实 path 列表——AI 必须基于真实数据列文档名，不能脑补
    # （没这个列表，AI 只有数字 4 + "≤5 篇列完整 path" 约束 → 100% 编 4 个假 path）
    pending_paths=""
    if [[ "$needs_embed" -gt 0 ]] && command -v sqlite3 &>/dev/null; then
      pending_paths=$(sqlite3 ~/.cache/qmd/index.sqlite "
        SELECT d.collection || '/' || d.path
        FROM documents d
        LEFT JOIN content_vectors cv ON cv.hash = d.hash AND cv.seq = 0
        WHERE d.active = 1 AND cv.hash IS NULL
        ORDER BY d.collection, d.path;
      " 2>/dev/null | sed 's/^/  • /')
    fi

    collection_summary=$(echo "$update_output" | grep -E '^(\[[0-9]+/[0-9]+\]|Indexed:)' | sed 's/^/  /')
    status_output=$(qmd status 2>&1 | head -40)

    PAYLOAD=$(cat <<EOF
[QMD SessionStart 索引同步报告]

✓ qmd update 已完成（元数据 + BM25 索引同步到最新）

每个 collection 增量：
$collection_summary

⏳ 待生成向量的文档数：${needs_embed}
   （此数字 = AI 决策依据；qmd status 的 Models 字段不反映环境变量覆盖，看实际向量需求请以本字段为准）

待 embed 的具体文档 path 列表（**强约束**：AI 在尾部追加索引提示时必须直接复制本列表，严禁脑补、改名、添油加醋；如本列表为空但 needs_embed > 0，说明 sqlite3 不可用，按 collection 汇总即可）：
${pending_paths:-  （sqlite3 不可用或暂无待 embed 文档）}

当前索引概况：
$status_output

—— 给 AI 的指引（核心原则：告知 → 询问 → 用户决定） ——
按 qmd-maintain skill 的「SessionStart 决策树」处理上面的「待生成向量的文档数」。

  • needs_embed == 0
      → 完全静默，正常进入对话，不在回复中提任何 QMD 字眼

  • needs_embed > 0（不再区分大小增量，统一处理）
      → 第一步：先正常回复用户的实际问题（"你好" / "指南" / 任意问题）
      → 第二步：在回复**末尾**用 --- 分隔追加索引提示
           ◦ ≤ 5 篇（含 1、2、3、4、5 篇）：**逐一列完整 path**，严禁汇总
                例：检测到 1 篇文档变动：
                  • 项目_大师姐/IP档案/IP画像.md
           ◦ > 5 篇：按 collection 汇总（"知识库：8 篇"）
           ◦ 说明影响（"语义检索会漏召回这几篇的最新内容"）
           ◦ 询问 Y/N（"要现在更新吗？时间取决于文档大小，请稍候"）
      → 第三步：用户 Y → 跑 qmd embed，跑前/跑后各一行反馈
      → 第四步：用户 N 或继续聊别的 → 视为放弃，本会话不再追问

⛔ 四条强制约束（违反 = Red Flag）：
  • 严禁未经用户同意就静默跑 qmd embed——用户打招呼等 1 分钟会以为 AI 卡死
  • 严禁把索引提示放在主回复**之前**——必须放后面，不能打断用户主对话节奏
  • 严禁在提示里写"预计 X 秒""约 X 分钟"等具体数值——QMD 时间不可准确预估，给死值容易翻车，统一用模糊词（"时间取决于文档大小""稍等片刻"）
  • ≤ 5 篇时严禁用"项目_X：1 篇"这种汇总——必须列完整 path。1 篇时列文件名是用户判断"是不是我刚改的""有没有异常变动"的最佳信号
  • **严禁脑补 path**——必须**逐字复制**上面"待 embed 的具体文档 path 列表"，连排序都不要变。AI 没有真实数据时编造文件名 = 用户失去判断信号 = Red Flag

🔁 双保险时机说明：
  入口 A（本 hook）只是"会话级广播"——首条主回复尾部追加，用户可能看不到。
  入口 D（brainstorm 检索前健康检查）是"上下文相关警告"——AI 真要 query 时再问一次（script-create 走漏斗封口、不检索，不触发入口 D）。
  两者协同：用户在 A 选 N → D 触发时仍会再问（用户可能在创作时改主意要索引）。
EOF
)
  fi
fi

# ============ 5. 用 python3 包成 hookSpecificOutput JSON ============
# Claude Code 2.x 规范：SessionStart hook 必须输出 {"hookSpecificOutput": {...}} 才能稳定注入 context
# 不能用纯 stdout（已知 bug：会被静默吞掉，见 issue #13650）

if command -v python3 &>/dev/null; then
  python3 -c "
import json, sys
payload = sys.stdin.read()
print(json.dumps({
    'hookSpecificOutput': {
        'hookEventName': 'SessionStart',
        'additionalContext': payload
    }
}))
" <<< "$PAYLOAD"
else
  # python3 不可用时的极端兜底：手工 escape（不完美，但能跑）
  ESCAPED=$(echo "$PAYLOAD" | sed 's/\\/\\\\/g; s/"/\\"/g' | awk 'BEGIN{ORS="\\n"}{print}')
  echo "{\"hookSpecificOutput\":{\"hookEventName\":\"SessionStart\",\"additionalContext\":\"${ESCAPED}\"}}"
fi

# 记录到日志确认输出长度
echo "[$(date '+%Y-%m-%d %H:%M:%S')] payload length: ${#PAYLOAD} bytes" >> "$LOG_FILE"

exit 0
