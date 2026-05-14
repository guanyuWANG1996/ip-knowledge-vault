---
name: project-init
description: >
  新建 IP 项目。当用户要求创建新项目、新建 IP、初始化项目时触发。
  关键词：新建项目、创建项目、新 IP、初始化项目
---

# 新建 IP 项目

一键创建符合 V3 知识库规范的 IP 项目目录结构和初始文件。

## 信息收集

先读取 `知识库/分析框架.md` 的标签约束，然后用**自然语言序号列表**一次性向用户提问。不要使用 AskQuestion 工具。

提问格式示例：

```
请告诉我：
1. 项目名称叫什么？
2. 行业是哪个？（可从以下选择：保险、体育、教育、科技、美食、健身、财经、法律、医疗、职场，或输入其他）
3. IP 定位一句话描述是什么？（包含身份 + 内容方向 + 差异化点。例：专业但敢自嘲的港险代理人——拆销售套路，讲反直觉的真相）
```

用户回答后自动解析，无需二次确认（除非关键信息缺失）。如果用户在触发时已经给出了部分信息，跳过已知项，只问缺失的。

> **不问平台**：IP 画像不存平台字段，平台维度由对标收集的 frontmatter 承载（每篇对标的 `source` 字段）。

## 创建步骤

**统一使用 `obsidian create` 创建所有文件。** 不要用 `mkdir`——`obsidian create` 会自动创建父目录。`脚本/` 目录不需要预创建，首次创建脚本时自然生成。

> ⚠️ **铁律：obsidian create 之后、Write 之前必须 Read 一次该新文件**
> Claude Code 的 Write 工具有硬约束："必须先 Read 该路径才能 Write"。`obsidian create` 是 Bash 命令不算 Read，跳过这步直接 Write 会报 `File has not been read yet`，导致 3 个文件都失败、AI 撞错后还要补 Read 浪费 30+ 秒。
>
> **正确序列（每个文件都按这 4 步走）**：
> 1. `Read 知识库/模板/{xxx}模板.md` — 读模板内容
> 2. `obsidian create path="..."` — 建空文件（仅 frontmatter）让 Obsidian 感知到
> 3. `Read {新文件路径}` — 让 Claude Code 缓存该 path（这步必不可少）
> 4. `Write {新文件路径}` — 覆盖完整内容

确认信息后，按顺序创建以下 3 个文件：

### 1. 创建 IP 画像

按"模板单一来源"原则——必须 Read 最新模板再填充。IP 画像保持精简（5 节正文），其他维度由独立档案文件承载。

```
1. Read 知识库/模板/IP画像模板.md
2. 用 obsidian create 建空文件，路径：项目_{项目名}/IP档案/IP画像.md
   仅写 frontmatter（type、项目、行业）
3. Read 项目_{项目名}/IP档案/IP画像.md（让 Claude Code 缓存 path，必不可少）
4. 准备完整内容（基于步骤 1 模板 + 占位符替换）：
   - {{项目名}} → 实际项目名（含 H1 标题、Dataview 查询路径）
   - "一句话定位" 节填用户提供的定位（删 callout 例子，保留 callout 引导）
   - 其他 4 节（目标受众画像 / 人设侧写 / 内容支柱 / 关联档案）保持模板原貌（callout 引导 + "（在这里写）" 占位），等用户后续按需填或让 AI 基于 IP档案/ 共创
5. 用 Write 工具覆盖完整内容
```

### 2. 创建偏好档案

按"模板单一来源"原则——不要 inline 模板内容，必须 Read 最新模板再填充。

```
1. Read 知识库/模板/preference_log模板.md
2. 用 obsidian create 建空文件，路径：项目_{项目名}/preference_log.md
   仅写 frontmatter（type、项目、最后校准、脚本数）
3. Read 项目_{项目名}/preference_log.md（让 Claude Code 缓存 path，必不可少）
4. 按模板的占位符填充规则填好（{{项目名}} → 实际项目名；圆括号说明文字保留为"待沉淀"提示，因为这是首次创建）
5. 用 Write 工具覆盖完整内容
```

### 3. 创建选题库

按"模板单一来源"原则——必须 Read 最新模板再填充。选题库是创作者长期累积的选题灵感池，初始化时仅落骨架，分类示例保留供创作者参考。

```
1. Read 知识库/模板/选题库模板.md
2. 用 obsidian create 建空文件，路径：项目_{项目名}/IP档案/选题库.md
   仅写 frontmatter（type、项目、分类、最后更新、tags）
3. Read 项目_{项目名}/IP档案/选题库.md（让 Claude Code 缓存 path，必不可少）
4. 按模板填充：{{项目名}} → 实际项目名；保留完整的「使用方式」Callout（这是创作者后续维护本库的指引）；保留示例分类骨架（提示创作者怎么挂对标）
5. 用 Write 工具覆盖完整内容
```

### 4. 接入 QMD 索引（项目 collection 注册）

新建项目目录后必须接入 QMD，否则后续 `brainstorm` 在该 IP 上的检索会落空。本步骤遵循「幂等检查 → add → context → update」原子流程，**不调 `qmd-maintain` skill**（那是给"已存在但漏接入"的兜底场景用的）。

```bash
# Step 1：幂等检查（防止重复 add 报错）
if ! qmd collection list 2>/dev/null | awk '{print $1}' | grep -Fxq "项目_{项目名}"; then
  qmd collection add "./项目_{项目名}" --name "项目_{项目名}"
fi

# Step 2：挂 context（让检索结果带上 IP 描述，提升 LLM 重排准确度）
# context 用刚才用户给的"定位"字段拼一句话即可
qmd context add "qmd://项目_{项目名}" "{项目名} IP 项目（{行业}）：{定位}。包含 IP 画像、偏好档案、选题库、历史脚本。"

# Step 3：扫描元数据
qmd update --collection "项目_{项目名}"

# Step 4：嵌入
# 新建项目此刻只有 3 个小文档（IP 画像、preference_log、选题库），属于"小增量"
# → 按 qmd-maintain skill 决策树 case 2，静默串行执行 embed
qmd embed
```

**失败处理**：
- `qmd` 命令未找到 → 提示用户跟 AI 说"初始化"触发 guide skill 自动接管，但**不阻塞** project-init 完成（文件已创建，索引可后续补）
- `qmd add` 报"already exists" → 说明 list 检查与 add 之间有竞态，跳过即可，继续执行 context → update → embed

## 创建完成后

向用户确认：

1. 展示创建的文件列表 + QMD 接入状态
2. 提醒下一步：
   - 如果有飞书上的项目文档（背景调研、账号策略等），可以用 `feishu-to-obsidian` 导入到 `项目_{项目名}/IP档案/`
   - 开始收集行业对标视频：用对标收集工具下载到 `原始素材/`，按 [[对标分析指南]] 走 Qwen Omni-Plus 多模态分析流程，校准后入 `对标收集/`
   - 准备好后用 `brainstorm` 启动选题探索

## Red Flags

- ❌ **不要创建 hot.md**——V3 已废弃这个文件，会话上下文由 Claude Code 的 jsonl 天然承载
- ❌ **不要 inline 任何模板内容**（IP画像 / preference_log / 选题库）——必须 Read `知识库/模板/*` 再填充，避免双份漂移
- ❌ **不要给 IP 画像加"平台 / 细分领域"等字段**——IP 画像精简到 frontmatter 3 字段（type/项目/行业）+ 5 节正文（一句话定位/受众/人设/内容支柱/关联档案），平台维度由对标的 frontmatter 承载
- ❌ **不要主动追加"观察记录"区**——V3 偏好观察机制已取消，由 `preference-analyze` Skill 独立批量分析
- ❌ **不要跳过 QMD 接入步骤**——文件创建完不接入索引，后续 brainstorm 会找不到这个 IP 的素材；用户也可能误以为是"AI 检索能力差"
- ❌ **不要在 add 前不检查 list**——QMD 的 collection add 不幂等，会报错
- ❌ **不要 obsidian create 完直接 Write**——Claude Code 强制要求 Write 前必须 Read 该 path，跳过 Read 桥接会报 `File has not been read yet`，3 个文件全失败，浪费 30+ 秒来回
