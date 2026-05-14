#!/usr/bin/env bash
# 06-qmd-index.sh —— QMD collection 接入 + 索引嵌入 + 维度校验 + reranker 预热
#
# 设计语义：
#   - vault / env / collection add / update：幂等且快，永远跑
#   - embed：增量秒级；首次会从 hf.co 下 ~610MB 嵌入模型（耗时点 1）
#   - 维度校验：识破 qmd 显示 bug（写日志说 default 但实际跑 Qwen3）
#   - reranker 预热：首次会下 ~610MB 排序模型（耗时点 2），缓存后跳过
#
# 网络依赖：
#   - 仅在【缓存缺模型】时需要 hf.co 可达，已缓存场景完全离线可跑
#   - 缓存缺失场景会先跑 ensure_hf_reachable 预检，不通即提前停下给指引
#     （对国内 Clash 系用户最常见的"无声卡死 4-10 分钟"场景的精准止血）
#
# 退出码：0 = 索引就绪；1 = 失败（网络 / 维度 / 嵌入异常）

set -euo pipefail
source "$(dirname "$0")/lib.sh"

section "06 QMD 索引（collection + embed + reranker）"

EXPECTED_EMBED="hf:Qwen/Qwen3-Embedding-0.6B-GGUF/Qwen3-Embedding-0.6B-Q8_0.gguf"
INDEX_DB="$HOME/.cache/qmd/index.sqlite"
MODELS_DIR="$HOME/.cache/qmd/models"

# ============ 网络可达性预检 helper ============
# 用法：ensure_hf_reachable "<场景描述>"
# 仅在「即将下载模型」时调用——cache 已有则不必预检（qmd 走本地缓存，离线可跑）
#
# 设计原因：qmd 在 macOS 上的"下载卡死"对用户是黑箱（无任何输出 4-10 分钟），
# 大概率是国内网络默认不分流 hf.co + Clash 类客户端「系统代理」不覆盖命令行进程。
# 提前一秒钟 HEAD 一次 hf.co，把"无声等待"换成"明确指引"。
ensure_hf_reachable() {
  local scenario="$1"
  info "网络预检：HEAD https://huggingface.co （即将$scenario）..."
  if curl -sI --max-time 8 https://huggingface.co >/dev/null 2>&1; then
    ok "huggingface.co 可达"
    return 0
  fi
  err "huggingface.co 当前不可达，无法$scenario"
  err ""
  err "诊断要点："
  err "  • qmd 把 huggingface.co 的下载地址 hardcode 在源码里，不读 HF_ENDPOINT 环境变量"
  err "  • 仅【首次下载模型】需要 hf.co 可达；模型缓存到 ~/.cache/qmd/models/ 后日常运行不需要"
  err ""
  err "常见修复："
  err "  • Clash / Surge / V2Ray 等客户端：开【虚拟网卡 / TUN / 增强模式】"
  err "    （仅开【系统代理】不够——命令行进程不读系统代理，只走环境变量或 TUN）"
  err "  • 或在终端 export http_proxy / https_proxy 指向客户端的本地代理端口"
  err "  • 验证：curl -I --max-time 10 https://huggingface.co 返回 HTTP/2 200/301 才算通"
  err ""
  err "修复后重跑本脚本即可（已有 collection / 已下载模型都会被复用）"
  exit 1
}

# === 0. Vault 根目录验证 ===
if [[ ! -d "对标收集" || ! -d "知识库" ]]; then
  err "当前目录不像 IP 知识库 vault 根目录（缺少 对标收集/ 或 知识库/）"
  err "请 cd 到 vault 根目录后再执行"
  exit 1
fi
ok "Vault 根目录确认：$(pwd)"

# === 1. 环境变量校验（依赖 05-shell-env.sh）===
if [[ "${QMD_EMBED_MODEL:-}" != "$EXPECTED_EMBED" ]]; then
  warn "QMD_EMBED_MODEL 在当前 shell 未生效，临时 export"
  export QMD_EMBED_MODEL="$EXPECTED_EMBED"
fi
export QMD_GENERATE_MODEL="${QMD_GENERATE_MODEL:-file:///dev/null}"

# === 2. 维度异常自动重建（768 历史 bug） ===
if [[ -f "$INDEX_DB" ]] && command -v sqlite3 &>/dev/null; then
  schema=$(sqlite3 "$INDEX_DB" ".schema vectors_vec" 2>/dev/null || echo "")
  dim=$(echo "$schema" | grep -oE 'float\[[0-9]+\]' | grep -oE '[0-9]+' || echo "")
  if [[ "$dim" == "768" ]]; then
    warn "检测到 768 维历史索引（错误模型 embeddinggemma），自动重建"
    rm -f "$HOME/.cache/qmd/index.sqlite"*
    ok "已清除旧索引"
  fi
fi

# === 3. Collection 接入（幂等） ===
section "Collection 接入"

collection_exists() {
  qmd collection list 2>/dev/null | awk '{print $1}' | grep -Fxq "$1"
}

add_collection_safe() {
  local path="$1" name="$2" context="$3"
  if collection_exists "$name"; then
    ok "[$name] 已存在"
  else
    info "添加 [$name] → $path"
    qmd collection add "$path" --name "$name" >/dev/null
    ok "[$name] 创建完成"
  fi
  qmd context add "qmd://$name" "$context" >/dev/null 2>&1 || true
}

add_collection_safe "./对标收集" "对标收集" \
  "已分析的对标视频文档，每篇含口播文字稿、综述（场景/受众/目的/人设/一句话定位）、文案分析、综合评估"

add_collection_safe "./知识库" "知识库" \
  "全局知识资产：分析框架、违禁词与平台规范、通用创作偏好、模板等方法论资产"

add_collection_safe "./使用指南" "使用指南" \
  "用户视角的知识库说明书：快速开始、能力总览、架构理念、用户故事、文档规范、对标分析指南、飞书集成指南"

# 归档 collection：常驻接入，承接已结项 IP（项目目录从根 mv 进 ./归档/ 后会被这里覆盖）
# 即使初始为空也保留——QMD 是 content-addressable 设计，项目 mv 进归档时复用 embedding 零重算
add_collection_safe "./归档" "归档" \
  "已结项 IP 项目存档：仍保留可被语义检索作为知识资产沉淀，但日常工作区视觉上从根目录淡出"

# 项目 collection（动态扫描）
shopt -s nullglob
project_dirs=( ./项目_*/ )
shopt -u nullglob
if (( ${#project_dirs[@]} > 0 )); then
  for dir in "${project_dirs[@]}"; do
    project=$(basename "$dir")
    add_collection_safe "./$project" "$project" \
      "$project IP 项目：IP 档案 + 偏好档案 + 历史脚本"
  done
fi

# === 4. update + embed（增量，幂等） ===
section "索引扫描与向量嵌入"
info "qmd update（毫秒级）..."
qmd update
ok "元数据扫描完成"

# 4.1 cache 缺嵌入模型 → 即将下载 → 预检 hf.co
embed_cached=$(ls "$MODELS_DIR" 2>/dev/null | grep -iE 'embedding' | grep -v '\.etag$' | head -1 || true)
if [[ -z "$embed_cached" ]]; then
  warn "本地未缓存 Qwen3-Embedding 模型，qmd embed 即将从 huggingface.co 下载 ~610MB"
  ensure_hf_reachable "下载 Qwen3-Embedding 模型"
fi

info "qmd embed（无新文档时秒级返回；首次会下载 ~610MB Qwen3-Embedding 模型）..."
echo -e "${GRAY}  ⚠ qmd embed 输出的 'Model:' 行有显示 bug，永远显示 default 名字；"
echo -e "    实际用的模型由 \$QMD_EMBED_MODEL 决定，下方维度验证才是真相${NC}"
qmd embed
ok "向量嵌入完成"

# === 5. 维度验证（识破 qmd 显示 bug） ===
info "验证 embed 实际使用的模型（看物理向量维度）..."
if [[ -f "$INDEX_DB" ]] && command -v sqlite3 &>/dev/null; then
  schema=$(sqlite3 "$INDEX_DB" ".schema vectors_vec" 2>/dev/null || echo "")
  dim=$(echo "$schema" | grep -oE 'float\[[0-9]+\]' | grep -oE '[0-9]+' || echo "")
  case "$dim" in
    1024)
      ok "vec0 表 schema = float[1024] → 已用 Qwen3-Embedding ✓"
      ;;
    768)
      err "vec0 表 schema = float[768] → 仍是 embeddinggemma！"
      err "QMD_EMBED_MODEL 在 qmd embed 时没生效"
      err "解决：重启终端让 ~/.zshenv 生效，再重跑本脚本"
      exit 1
      ;;
    *)
      warn "无法识别 vec0 维度：$schema"
      ;;
  esac
else
  warn "找不到 sqlite3 或索引文件，跳过维度验证"
fi

# === 6. Reranker 预热（仅在缓存缺失时跑） ===
section "Reranker 模型"
reranker_cached=$(ls "$MODELS_DIR" 2>/dev/null | grep -iE 'reranker' | grep -v '\.etag$' | head -1 || true)

if [[ -n "$reranker_cached" ]]; then
  ok "Reranker 已缓存（$reranker_cached），跳过预热"
else
  warn "本地未缓存 Qwen3-Reranker 模型，预热即将从 huggingface.co 下载 ~610MB"
  ensure_hf_reachable "下载 Qwen3-Reranker 模型"

  info "首次预热 reranker（下载 ~610MB Qwen3-Reranker-0.6B）..."

  # CI=1 环境下 qmd 拒绝跑 LLM，临时清掉
  saved_ci="${CI:-}"
  unset CI || true

  warmup_output=$(qmd query $'lex: 预热占位测试\nvec: 预热占位测试' -n 1 2>&1) || {
    warn "预热 query 返回非 0（如无 download/网络错误，预热基本完成）"
    echo "$warmup_output" | head -10
  }
  [[ -n "$saved_ci" ]] && export CI="$saved_ci"
  ok "Reranker 已缓存到 $MODELS_DIR"
fi

# === 7. 完成 ===
section "✅ 索引就绪"
qmd status 2>/dev/null | head -20 || true
