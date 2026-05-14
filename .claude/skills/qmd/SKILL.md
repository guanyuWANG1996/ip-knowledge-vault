---
name: qmd
description: 使用 QMD 检索本知识库的对标视频、IP 档案、知识方法论。当用户提选题方向、问"有没有相关的对标/方法论"、或在 brainstorm 阶段需要召回素材时触发。
allowed-tools: Bash(qmd:*), mcp__qmd__*
---

# QMD - Quick Markdown Search（本 vault 版本）

本 vault 知识库的语义检索手册。

> 本 vault **强制使用 typed query document** 形式，不使用 expand 模式。详见下方「调用约束」段。如果你在其他项目用过 QMD 默认的 `qmd query "<纯文本>"` 自动 expand，请在本 vault 把这条直觉从记忆里删除——本 vault 走另一套调用模式。

## Status

!`qmd status 2>/dev/null || echo "Not installed: npm install -g @tobilu/qmd"`

## ⚠️ 报错速查（看到这个错误先读这一段）

如果调用 qmd 时看到类似报错：

```
Error: No model file found at "/Users/.../models/file:/dev/null"
    at resolveModelFile (.../node-llama-cpp/.../resolveModelFile.js)
    at LlamaCpp.ensureGenerateModel (.../qmd/dist/llm.js)
```

**这是本 vault 故意设的物理拦截，不是环境损坏**。 触发条件：有人/AI 用了被禁用的 expand 调用形式——

- ❌ `qmd query "<纯文本>"`（CLI 默认 expand 模式）
- ❌ `qmd vsearch "<纯文本>"`（向量 expand 模式）
- ❌ MCP `mcp__qmd__query` 的 `searches` 项不带 `type` 字段

vault 在 `.mcp.json` 和 `~/.zshenv` 里都把 `QMD_GENERATE_MODEL` 设成无效路径 `file:///dev/null`，让 expand 调用立即报错——目的是防止 query expansion 模型对中文查询做出降质改写（实测会显著拉低 reranker 之前的候选池质量）。

**唯一正确做法**：改用下面「调用约束」里的 typed query 形式（`lex:` / `vec:` / `hyde:`）即可。

**绝对不要尝试以下"修复"**：
- ❌ 重装 qmd（环境没坏，重装也会被同一份配置再次拦截）
- ❌ 修改 `QMD_GENERATE_MODEL` 让它指向真实模型（会导致中文检索质量回退）
- ❌ 清缓存、改 PATH、动 `~/.cache/qmd/models/`（与本错误无关）

## 调用约束（本 vault 强制规范）

所有检索调用必须采用以下两种形式之一：

```bash
# A. typed query document（默认推荐：BM25 + 向量 RRF 融合 + reranker 精排）
qmd query $'lex: <搜索词>\nvec: <搜索词>' -n 5

# B. 纯 BM25（无 LLM，最快，适合精确关键词命中）
qmd search "<搜索词>"
```

**禁止形式**：`qmd query "<纯文本>"` 和 `qmd vsearch "<纯文本>"`——这两种会触发 query expansion 模型，本 vault 已通过 `QMD_GENERATE_MODEL=file:///dev/null` 物理禁用，调用会立即报错。

## MCP: `query`

调用 `mcp__qmd__query` 时，`searches` 字段**必须**显式声明 type，不传纯字符串：

```json
{
  "searches": [
    { "type": "lex", "query": "招募 团队" },
    { "type": "vec", "query": "招募新人的话术体系" }
  ],
  "collections": ["项目_大师姐"],
  "limit": 5
}
```

### Query Types

| Type | Method | Input |
|------|--------|-------|
| `lex` | BM25 | 关键词 — 精确词、专有名词、代码标识符 |
| `vec` | Vector | 自然语言短语 — 语义匹配 |
| `hyde` | Vector | 假设性答案 — 用 50-100 字描述"答案该长什么样" |

### Writing Good Queries

**lex（关键词）**
- 2-5 个词，去掉填充词
- 精确短语：`"团队招募"`（带引号）
- 排除词：`招募 -保险`（减号前缀）
- 中文短语之间用空格分词

**vec（语义）**
- 完整自然语言问题
- 越具体越好：`"大师姐如何讲招募的高底薪保障"`
- 带上下文：`"在港险背景下，招募团队的差异化卖点"`

**hyde（假设答案）**
- 写 50-100 字"答案大致长什么样"
- 用你预期会出现在结果文档里的词汇
- 适合主题清晰但不知道作者怎么表达的场景

### Intent（消歧）

当查询词有歧义时，加 `intent` 引导结果方向：

```json
{
  "searches": [
    { "type": "lex", "query": "保障" }
  ],
  "intent": "港险产品的客户保障设计，而非员工福利"
}
```

Intent 影响 reranking、chunk 选择和 snippet 提取，本身不参与检索，是消歧信号。例如"保障"在本知识库里可能是产品保障，也可能是员工保障——intent 把方向钉死。

### Combining Types

| 目标 | 推荐组合 |
|------|----------|
| 精确关键词命中 | `lex` only（或直接用 `qmd search`） |
| 已知主题但不确定文档用什么词 | `lex` + `vec` |
| 复杂主题 / 抽象概念 | `lex` + `vec` + `hyde` |
| 词义模糊的场景 | 任意组合 + `intent` |

> 第一个 query 在 RRF 融合时拿 2x 权重——把你最有把握的查询写在第一位。

### Lex Query Syntax

| 语法 | 含义 | 例子 |
|--------|---------|---------|
| `term` | 前缀匹配 | `招` 命中"招募" |
| `"phrase"` | 精确短语 | `"团队招募"` |
| `-term` | 排除 | `招募 -保险` |

注：`-term` 仅在 lex 中生效，vec/hyde 不支持。

### Collection Filtering

本 vault 的 collections：
- `对标收集` — 已分析的对标视频文档
- `知识库` — 全局方法论 / 模板 / 偏好
- `项目_<IP>` — 各 IP 项目（动态，由 project-init / qmd-maintain 注册）

```json
{ "collections": ["对标收集"] }                    // 单个
{ "collections": ["对标收集", "项目_大师姐"] }     // 多个 OR
```

省略 `collections` 字段则全库检索。

## Other MCP Tools

| Tool | 用途 |
|------|-----|
| `get` | 按路径或 `#docid` 取单个文档 |
| `multi_get` | 按 glob / 列表批量取 |
| `status` | collection 与索引健康度 |

## CLI

```bash
qmd query $'lex: <关键词>\nvec: <自然语言>'  # 标准检索（推荐）
qmd query $'lex: X\nvec: Y\nhyde: Z'           # 带 hyde 的复杂检索
qmd search "<关键词>"                          # 纯 BM25，无 LLM，最快
qmd query --json --explain $'lex: X\nvec: Y'   # 带 RRF + rerank 评分追踪
qmd get "#abc123"                              # 按 docid 取
qmd multi-get "项目_大师姐/脚本/*.md" -l 40    # 按 glob 批量取
qmd multi-get docA.md,docB.md                  # 逗号分隔列表，保序
```

## HTTP API

```bash
curl -X POST http://localhost:8181/query \
  -H "Content-Type: application/json" \
  -d '{"searches": [{"type": "lex", "query": "test"}, {"type": "vec", "query": "test"}]}'
```

## 索引维护

新建/更新/删除 collection、`qmd update`、`qmd embed` 等运维操作不在本 skill 职责内，由 `qmd-maintain` skill 负责。
