---
name: feishu-to-obsidian
description: 将飞书文档抓取并保存为标准 Markdown 到当前 Obsidian Vault。当用户要保存、导入、收藏飞书文档到知识库时触发。
metadata:
  requires:
    bins: ["lark-cli", "python3", "obsidian"]
    optional_bins: ["markitdown"]
---

# feishu-to-obsidian

## 核心流程：分析 → 确认 → 转换

收到飞书 URL 后，**不要直接转换**，按以下三步执行。

### 第一步：分析文档结构

用 `lark-cli docs +fetch` 获取原始内容（不用 feishu_fetch.py，避免下载图片等副作用）：

```bash
lark-cli docs +fetch --doc "<飞书URL>"
```

从返回的 JSON 中提取：
- **文档标题**：`data.title`
- **标题层级**：原始 markdown 中的 `#`/`##`/`###`，作为分组依据
- **子文档引用**：`<mention-doc token="xxx" type="yyy">标题</mention-doc>`
  - `type="docx"` 或 `type="wiki"` → 飞书文档，可转换
  - `type="bitable"` → 多维表格，不支持
  - `type="sheet"` → 电子表格，不支持
- **文件附件**：`<file token="xxx" name="filename.ext"/>`（PDF/Word/PPT/Excel）

同时扫描 Vault 中已有的 `项目_*` 目录，用于路径建议。

### 第二步：展示 + 确认

父文档（用户提供 URL 对应的文档本身）始终作为第一个可选项展示，无论是否有子文档。

#### 无子文档/附件时

```
已获取飞书文档「账号策划方案」✅
建议保存到：项目_大师姐/IP档案/账号策划方案.md

确认？或指定其他路径。
```

#### 有子文档/附件时

使用 Markdown 无序列表语法展示，层级通过缩进体现。不使用序号，不使用表格。

**展示格式**：
- 父文档独占首行，标注 ✅
- 分组标题（原文档中的 H1/H2）加粗，作为列表父项
- 可转换项（飞书文档、文件附件）：`- 标题/文件名 ✅`
- 不支持的类型：`- 标题 ⚠️ 原因`
- 文件附件自带扩展名，无需额外标注类型
- 每一级比上一级多缩进 2 空格

```
已获取「各项目终版素材汇总」✅

- **一、大师姐**
  - **策划**
    - 大师姐Nicole 港险账号策划 ✅
  - **背调**
    - Nicole姐 - IP人物背调完整整理 ✅
    - Nicole姐|标志性事件+金句+可用选题整理 ✅
  - **脚本**
    - 大师姐-脚本终版-第三批 ✅
    - 大师姐-终版脚本-第二批 ✅
    - 大师姐-终版脚本-第一批 ✅
  - **数据存档**
    - Nicole项目投流情况 ✅
    - Nicole数据分析 ⚠️ 多维表格
    - Nicole素材库汇总 ✅
- **三、姜会长**
  - **背调**
    - 姜总背调 ✅
    - 背调画像梳理 ✅
    - 2-访谈笔记整理.pdf ✅
    - 3-姜会长IP定位表+初步选题.pdf ✅
    - 20250720 姜总访谈录音（全文）.docx ✅
  - **脚本**
    - 姜会长第八批脚本2.0-执行 副本 ✅
    - 姜会长第七批-脚本 ✅
    - ...
  - **复盘**
    - 姜会长项目-复盘表 ✅
    - 4-数据复盘.xlsx ✅
- **四、玲珑项目**
  - ...
```

展示完文档结构后，紧接着给出**默认导入方案**（减法模式，默认全部可转换项 + 父文档）：

```
默认导入方案：

  父文档 → 项目_大师姐/IP档案/各项目终版素材汇总.md
  大师姐/策划+背调 → 项目_大师姐/IP档案/
  大师姐/脚本 → 项目_大师姐/脚本/
  姜会长/背调 → 项目_姜会长/IP档案/
  姜会长/脚本 → 项目_姜会长/脚本/
  玲珑/全部 → 项目_玲珑/

  已跳过：不支持的类型（多维表格/电子表格）

确认导入？或告诉我调整，比如"去掉父文档"、"只导入大师姐"、"去掉姜会长的脚本"。
```

**交互原则**：
1. 用户通过层级名称操作（"大师姐的背调"、"姜会长全部"、"去掉父文档"），不要求记序号
2. 默认全部导入可转换项（含父文档），用户做减法
3. 路径基于 Vault 已有 `项目_*` 目录建议，已有的直接用，没有的标注将自动创建
4. 用户已在原始指令中明确范围/路径时（如"把大师姐的文档导入 IP档案"），跳过完整列表，直接确认匹配项

### 第三步：执行转换 + 结果报告

**飞书文档**（mention-doc type=docx/wiki）→ `feishu_fetch.py`（**禁止**绕过脚本手动转换，确保幂等）：

```bash
python3 -B .claude/skills/feishu-to-obsidian/scripts/feishu_fetch.py "<token>" "<目标路径>"
```

**文件附件**（file 标签，PDF/Word/PPT/Excel）→ `lark-cli` 下载 + `markitdown` 转换：

```bash
# 检查 markitdown
which markitdown || pip3 install --break-system-packages 'markitdown[pdf,docx,pptx,xlsx]'

# 下载 → 转换 → 保存
lark-cli drive +download --file-token "<token>" --output "/tmp/<filename>" --overwrite
markitdown "/tmp/<filename>" -o "/tmp/<title>.md"

# 读取转换结果，手动构建 frontmatter（title 取文件名、source 取 file_token）
# 再用 obsidian create 创建文件 + Write 写入完整内容
# 目标路径遵循自动 Frontmatter 规则（路径包含 项目_XXX/ 和子目录即可自动推断）
```

**转换完成后汇总报告**：

```
转换完成（5/6）：

✅ 大师姐Nicole 港险账号策划 → 项目_大师姐/IP档案/账号策划.md
✅ Nicole姐 - IP人物背调完整整理 → 项目_大师姐/IP档案/人物背调.md
✅ 大师姐-脚本终版-第三批 → 项目_大师姐/脚本/脚本终版-第三批.md
⚠️ Nicole数据分析 — 多维表格，无法转换
❌ Nicole项目团队分工及执行流程规范 — 无权限，需申请文档权限

还需要处理其他文档吗？
```

## 自动 Frontmatter

脚本从目标路径自动推断，无需手动补充：

| 路径模式 | 自动添加 |
|---------|---------|
| `项目_XXX/...` | `项目: XXX` |
| `.../IP档案/...` | `type: IP档案` |
| `.../脚本/...` | `type: 脚本` |
| `.../对标收集/...` | `type: 对标收集` |
| 其他路径 | 仅基础字段（title/source/fetched/tags） |

## 转换规则概要

`feishu_fetch.py` 内编码的确定性规则（无 AI 判断）：

| 飞书标签 | Obsidian 输出 |
|---------|--------------|
| `<text color="X">` | `<span style="color:...">` 保留原色 |
| `<text bgcolor="Y">` | `<span style="background:...">` 保留背景色 |
| `<text color+bgcolor>` | `<span style="color:...;background:...">` 组合 |
| `<text 无样式属性>` | 剥标签保留内容 |
| `<file token="T" name="F"/>` | `📎 **F**（飞书文件: T）` 保留 token 便于后续下载 |
| `<image token="T"/>` | `![[T.ext]]` + 自动下载到 `原始素材/image/` |
| `<grid>` 纯图片 | pipe table 并排 + `![[img\|width]]` 尺寸控制 |
| `<grid>` 含文字 | 顺序平铺 |
| `<lark-table>` | HTML `<table>`（`<th>` 设 `font-weight:normal`，保留单元格内格式） |
| `<callout>` | `> [!tip]` Obsidian callout |
| `<mention-doc>` | `[标题]（飞书: token）` |
| `<!-- ... -->` | 移除（`Unsupported block type` 转可见占位） |
| `{align="center"}` | 移除 |

## 图片处理

- 图片下载到 `原始素材/image/`（匹配 Obsidian 附件目录设置）
- 文件名：`{飞书token}.{ext}`（ext 从 content_type 自动检测）
- 引用格式：`![[filename]]`（Obsidian vault-wide 搜索）
- Grid 内图片自动添加尺寸：`![[filename|300]]`

## 后续处理

脚本生成的文件可能需要人工调整：
1. **表格渲染**：复杂表格使用 HTML table，如效果不理想可手动调整
2. **图片排版**：grid 转 pipe table 是近似还原，像素级还原需手动微调

## 认证失败处理

若 lark-cli 返回认证错误，读取 `../lark-shared/SKILL.md` 处理后重试。
