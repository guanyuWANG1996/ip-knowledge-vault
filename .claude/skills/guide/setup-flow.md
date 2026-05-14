# AI 初始化执行手册（setup-flow）

> **本文档定位**：guide skill 的初始化分支专属手册，**给 AI 看**（不是给用户看）。用户向的初始化指南在 `使用指南/快速开始.md`。
>
> **触发**：用户说"初始化"/"帮我配置环境"/"第一次用"/"装好了"等明确意图，由 SKILL.md 路由表分流到本文件。
>
> **核心契约**：
> - 所有真实命令封装在 `scripts/01-09-*.sh`，AI 只负责按顺序串脚本 + 失败兜底（**禁止**跑 9 个脚本之外的修改性命令，详见 §2.5）
> - 涉及修改用户 `~/.zshenv` 等持久化操作 **静默执行不询问**（用户是非技术）
> - 长耗时步骤（脚本里有彩色 ANSI 输出）AI 把脚本输出**原样转给用户**，不做摘要
> - "完成"判定看 09-verify-setup.sh 退出码——0 = 全部就绪；非 0 = setup 未完成（详见 §3）

---

## §0. 触发判定

| 信号 | 处理 |
|---|---|
| "初始化" / "帮我配置环境" / "第一次用" / "新机器配好了" / "装完了" | 标准入口，从 §1 开始 |
| "继续初始化" / "刚才中断了继续" | 同标准入口（每个脚本自带自检 → 已就位则 skip → 天然断点续跑） |
| "重置环境" / "全部重新初始化" | 先确认（"会清掉 ~/.cache/qmd/，确认？"）→ `rm -rf ~/.cache/qmd/index.sqlite*` → 从 §1 开始 |
| "QMD 装失败了" / "嵌入维度报错了" | 直接跳到跑 `06-qmd-index.sh`（脚本会自动检测 768 维并重建） |

**不进入本 flow** 的信号：
- "指南" / "介绍" → SKILL.md 主路由表分流到 welcome.md
- "更新一下索引" / "重建索引" → 走 qmd-maintain skill（不属于初始化）

---

## §1. 执行（核心）

按顺序串行跑下列 9 个脚本。每个脚本**自检 → 已就位则 skip → 否则安装/配置**，AI 不需要预先扫描状态。

```bash
cd <vault 根目录>

bash .claude/skills/guide/scripts/01-base-tools.sh     # python3 / sqlite3 / curl
bash .claude/skills/guide/scripts/02-obsidian-cli.sh   # Obsidian CLI 验证 + PATH 兜底
bash .claude/skills/guide/scripts/03-bun.sh            # Bun 运行环境
bash .claude/skills/guide/scripts/04-qmd-cli.sh        # QMD CLI
bash .claude/skills/guide/scripts/05-shell-env.sh      # QMD_EMBED_MODEL 持久化
bash .claude/skills/guide/scripts/06-qmd-index.sh      # collection + embed + reranker
bash .claude/skills/guide/scripts/07-verify-hook.sh    # SessionStart hook JSON 验证
bash .claude/skills/guide/scripts/08-lark-cli.sh       # 飞书 CLI（认证延迟到首次使用）
bash .claude/skills/guide/scripts/09-verify-setup.sh   # 客观验收 checklist（必须全 ✓ 才许给完成汇报）
```

### 脚本职责速查

| # | 脚本 | 干什么 | 失败影响 |
|---|---|---|---|
| 01 | base-tools | 检测 python3/sqlite3/curl，缺则用 brew 装；macOS 没 brew 自动装 brew | 没这些后面所有脚本跑不动 |
| 02 | obsidian-cli | 验证 obsidian 命令可用；不可用试 PATH 兜底 | 写 .md 文件能力没了，所有写文件 skill 报废 |
| 03 | bun | 装 Bun（已有 bun 或 node 即跳过） | qmd 装不了 |
| 04 | qmd-cli | 装 @tobilu/qmd（含 npm 软链 fallback） | 检索全废 |
| 05 | shell-env | 写 QMD_EMBED_MODEL 到 ~/.zshenv（必须在 06 前；写 .zshenv 才能让 AI 非交互 shell 也读到） | 06 会用错模型写 768 维表 |
| 06 | qmd-index | collection add + update + embed + 维度校验 + reranker 预热（hf.co 不通时主动拦截给指引） | 检索质量差或不可用 |
| 07 | verify-hook | 跑 SessionStart hook 验 JSON 输出格式 | 新会话拿不到 QMD 状态 |
| 08 | lark-cli | 装 @larksuite/cli + Skills（不做认证） | 飞书相关 skill 不可用 |
| 09 | verify-setup | **客观验收 checklist**：工具链 / 环境变量 / 模型缓存 / 维度 / 索引内容 / collection——全 ✓ 才算 setup 完成 | **AI 给完成汇报前必须看到这一步全 ✓，否则属于虚假汇报** |

### 汇报规则

每跑完一个脚本：
- **退出码 0** → 简短汇报（"✓ [01] 基础工具就位 / [02] Obsidian CLI 就位 ..."）+ 继续下一个
- **退出码非 0** → 立即停下，按 §2 失败处理

如果脚本输出超过 5 行（说明在做实际安装/嵌入），AI 把彩色输出原样转给用户看进度，不做摘要。

---

## §2. 失败处理

任一脚本退出非 0 时统一格式汇报：

```
✗ [Bx] {脚本名} 失败

执行的命令：
  bash .claude/skills/guide/scripts/Bx-xxx.sh

错误输出（脚本最后 30 行）：
  {stderr 完整内容；超过 30 行则尾部 ... 截断}

可能原因：
  {列 1-3 个最常见原因，按概率排序}

我可以做：
  • 重试（脚本幂等，安全）
  • 跳过本步骤继续（注意：会影响 X 功能）
  • 给我看完整日志（如果你想自己排查）

告诉我选哪个？
```

**不要凭判断瞎试** —— AI 看到非 0 直接红旗汇报，让用户决定。失败兜底白名单留待真实使用场景积累。

### 已知失败 → 直接处理（不汇报给用户）

| 脚本 | 退出码非 0 但符合下列特征 | 处理 |
|---|---|---|
| 06-qmd-index.sh | stderr 含 "Detected 768-dim" | 已被脚本内部自动重建逻辑覆盖，再跑一次即可 |
| 07-verify-hook.sh | stderr 含 "INVALID_JSON" 但 hook 文件存在 | 检查 .claude/hooks/qmd-session-start.sh 是否被改坏；rebase / 重新拉取 vault |

---

## §2.5 setup 阶段 AI 行为铁律（防止"自由发挥救场"）

> **本节仅约束 setup 阶段**——日常使用 brainstorm / script-create / qmd-maintain 等 skill 时 AI 仍按各自 SKILL.md 流程工作，不受本节限制。
>
> setup 是高风险流程：多脚本串联 + 持久化用户配置 + 网络/缓存复杂失败。AI 在卡住时容易启动"全栈 debug 模式"自由发挥，绕过脚本的内嵌校验、把可恢复的环境推到不可恢复。下列 3 条铁律每一条都直接对应已发生的真实事故。

### 铁律 1：禁止跑 9 个脚本之外的修改性命令

setup 阶段 AI **只能跑** §1 列出的 9 个脚本 + 只读诊断命令。

**只读诊断白名单**（任何时候都可以跑）：
- `ls` / `cat` / `head` / `tail`
- `sqlite3 ... SELECT / .schema`（不带 DELETE/UPDATE/DROP）
- `qmd status` / `qmd collection list`（只读查询）
- `curl -I --max-time N`（HEAD 探测，不下载）
- `command -v` / `which` / `node --version` 等版本探测

**修改性命令黑名单**（**绝对禁止**，除非用户明示）：
- `sqlite3 ... DELETE / UPDATE / DROP / INSERT`
- `qmd embed` / `qmd embed --force`（直接调用，绕过 06 的 step 1 自检 + step 5 维度校验）
- `qmd collection rm / clear`
- `rm -rf ~/.cache/qmd/`（用户明说"重置环境"由 §0 触发判定处理，不在 setup 主流程内）
- 任何 0X 脚本未规定的 `>>` / `>` 写文件、`export` 持久化到 rc 文件

**禁止理由**：这些操作要么有破坏性（DELETE 索引），要么会绕过脚本内的层层校验（直接 `qmd embed` 跳过环境变量自检 + 维度校验，导致 768 维错误索引被偷偷生成）。

### 铁律 2：维度判断只信 06 脚本的 step 5

如果怀疑索引维度有问题，**唯一正确的判断方法**：

```bash
sqlite3 ~/.cache/qmd/index.sqlite ".schema vectors_vec"
```

看 schema 里的 `float[N]`：**1024 = Qwen3 ✓；768 = embeddinggemma ✗**。

**禁止用以下方法判断维度**：
- ❌ 看 blob 字节长度反推（vec0 是 sqlite-vec 虚拟表，向量是压缩/量化存储的，blob length ≠ dim × sizeof(float)）
- ❌ 看 `qmd embed` 输出的 "Model: ..." 行（**display bug**，永远显示 default 模型名，与实际加载的模型无关）
- ❌ 看 `vectors_vec_info` 表（vec0 元信息不在这里）

如果确认是 768 维 → **不许自己 DELETE / 重 embed**，直接重跑 06-qmd-index.sh，脚本内部 step 2 会自动检测并重建。

### 铁律 3：脚本卡住先停下汇报，禁止"挖坑式 debugging"

任一脚本超过合理时长（参考值：06 的 `qmd embed` 在网络通的前提下，vault 文档量级应在 5 分钟内有进度输出），**立刻停下不许继续动作**：

1. **原样汇报现场**给用户：cache 目录大小变化、`curl -I https://huggingface.co` 是否通、目标进程是否还活着（`ps aux | grep qmd`）
2. **等用户决策**：继续等 / 中断重跑 / 切网络后重跑
3. **禁止**：自己另起 `qmd embed` / 清 cache / 改环境变量"试试看"

设计原理：每个 0X 脚本的 happy path 和容错逻辑已由脚本作者完整设计；AI 在卡住时的"自由救场"会绕过这些设计，把"网络恢复后重跑就好"的可恢复故障，升级成"索引坏掉 + 用户失去信任"的不可恢复故障。

### 铁律 4：09 验收脚本必须由用户在终端跑——AI 不要自己 invoke

09-verify-setup.sh 的设计前提是「**用户的真实交互式 shell 环境**」（zsh 会读 ~/.zshenv，PATH 含 ~/.npm-global/bin）。

**Claudian / Cursor 等 GUI 应用的 Bash 工具**起的是非交互式 GUI 派生 shell，PATH 来自 macOS Launch Services（不读 ~/.zshenv），**会出现「终端跑全 ✓、Claudian 跑一堆 ✗」的假阳性**。

正确做法：

1. **AI 把命令贴给用户**让他在终端跑：

   ```bash
   bash ~/Documents/IP知识库/.claude/skills/guide/scripts/09-verify-setup.sh
   ```

2. 用户把执行结果（最后的 "全部就绪" / "✗ N 项失败" 行 + FIXES 列表）反馈给 AI
3. AI 凭用户反馈的真实结果给完成 / 失败汇报

**禁止**：AI 自己在 Claudian 的 Bash 工具里 invoke 09-verify-setup.sh，拿到 ✗ 结果当作"用户环境装坏了"。09 脚本本身会在检测到非交互 shell 时打 warning banner，但如果 AI 忽视 banner 仍然按结果汇报，就直接违反本铁律。

### 铁律 5：09 结果是"原子的"——禁止自创"核心 ✓ / 非核心 ✗"分类

09 输出有 ✓ 必有 ✗ 时，**setup 不算完成**。

**禁止**：
- ❌ 自创"X/Y 核心通过"叙事（"7/7 核心 ✓，2 项非核心 ✗，对使用没影响"）——09 的检查项**没有核心/非核心之分**，每一项都是 setup 出 ✓ 必须满足的契约
- ❌ 在汇报里加"是否影响使用"列，自行把 ✗ 软化为"暂不影响"——AI 无权判断哪个 ✗ 不影响使用，那是用户后续遇到具体场景才会暴露的问题
- ❌ 写"基本完成"/ "大部分就绪"/"主要功能可用"/"核心可用"等模糊词
- ❌ 把 09 结果重新包装成"绿/黄/红"等自定义状态系统

**正确反应**：把 09 的 ✗ 行 + FIXES 列表**原样**给用户，按 §2 失败处理流程让用户决策。

设计原理：09 是 setup 的客观闭合点，它的判断标准是 0/1 二值的（exit code 0 = 完成，非 0 = 未完成）。任何"分级解读"都是在重新引入主观判断，让 AI 又一次绕过设计好的客观闸门——这正是 2026-05 两次事故的同一个根因。

### 历史事故复盘

#### 事故 A：自由发挥救场（2026-05-10）

对应铁律：1 / 2 / 3

> 1. 用户首次 setup，06-qmd-index.sh 在 `qmd embed` 阶段因网络不通卡住 4 分钟无输出
> 2. AI 没有按【铁律 3】停下汇报，自己启动 debug 模式
> 3. AI 看到 `qmd embed` 输出 `Model: embeddinggemma`，违反【铁律 2】，没看 schema 直接看 blob length 推断"维度是 768"
> 4. AI 违反【铁律 1】跑 `DELETE FROM content_vectors` 清空了**实际正确的** Qwen3 索引（vec0 schema 真实是 float[1024]）
> 5. AI 重新 `qmd embed`（再次违反【铁律 1】），结果绕了一大圈又回到健康状态——但浪费用户 30 分钟、多下 610MB 模型流量、对索引可信度产生严重质疑
>
> **教训**：当 AI 在 setup 中"看到不对劲"时，正确反应是**停下汇报让用户决定**，而不是"我帮你修一下"。

#### 事故 B：在 Claudian 自己跑 09 + 软化语义（2026-05-11）

对应铁律：4 / 5

> 1. 新用户 setup 跑到 09 阶段，AI **没有按【铁律 4】把命令交给用户**，自己在 Claudian Bash 工具里 invoke 了 09-verify-setup.sh
> 2. 因 Claudian 的非交互 GUI shell 不读 ~/.zshenv，PATH 里没有 ~/.npm-global/bin，09 报告 `lark-cli` 和 `claude` 都 ✗
> 3. AI 又混淆"Claude Code npm CLI"和"Claude Desktop App"，误判 `claude` ✗ 是用户没装 Claude Code
> 4. **AI 违反【铁律 5】**，在汇报里写"7/7 核心通过，2 项非核心失败，对使用没影响"——把 09 的 ✗ 软化掉、自创"核心/非核心"分类，把"setup 未完成"包装成"基本完成"
> 5. 用户当场指出问题后 AI 才意识到，但实际原因是 GUI PATH 问题（终端跑 09 实际是全 ✓），如果 AI 第 1 步就按【铁律 4】让用户跑，根本不会走到这个错误链路上
>
> **教训**：09 必须由用户在终端跑；09 结果是原子的不许软化。**用户体感**："AI 一边说全套机制保护我不出错，一边自己第一个违反这套机制——这种自我矛盾比任何技术失败都更伤害信任。"

---

## §3. 最终汇报

> **铁律**：**用户在终端跑 09-verify-setup.sh 退出码 = 0（全 ✓）后**才允许给"初始化完成"。任何一项 ✗ → 不许给完成汇报，按 §2 失败处理。
>
> **触发方式**：AI 按【§2.5 铁律 4】把命令贴给用户，由**用户在终端**亲自跑 09，把结果反馈给 AI——而不是 AI 自己在 Claudian Bash 里 invoke。
>
> **背景**：历史上出过两次虚假汇报事故（详见 §2.5 历史事故复盘 A / B），根因都是 AI 凭主观判断重新定义"完成"。09 脚本是客观闭合点——只看用户反馈的 exit code 决定是否完成。

### 09 全 ✓ 时的状态卡

把 09 输出的 8 项打勾原样转给用户：

```
🎉 初始化完成！

09-verify-setup 全部通过：
  [1/8] ✓ 基础工具链（node / qmd / claude / obsidian / lark-cli）
  [2/8] ✓ 环境变量持久化（QMD_EMBED_MODEL = Qwen3，zsh 子进程可读）
  [3/8] ✓ 嵌入模型缓存（Qwen3-Embedding 0.6B Q8）
  [4/8] ✓ 排序模型缓存（Qwen3-Reranker 0.6B Q8）
  [5/8] ✓ 索引向量维度 = float[1024]
  [6/8] ✓ 索引内容 = N docs / M vectors
  [7/8] ✓ Collection 接入（对标收集 / 知识库 / 使用指南 / 归档 / + K 个项目）
  [8/8] ✓ GUI fallback 软链（~/.local/bin/qmd + lark-cli，Claudian 等 GUI 应用可用）

附加：
  ✓ SessionStart hook 链路（07 验证通过）
  ✓ 飞书 CLI 就位（认证未做，首次用飞书功能时跟我说"配置飞书"）

接下来你可以：
  • 「指南」 → 看简短能力地图
  • 「能力总览」 → 看完整 skill 清单
  • 「新建项目 XX」 → 直接开干一个 IP
```

### 09 有 ✗ 时

按 §2 失败处理统一格式汇报，**严格遵守【§2.5 铁律 5】**——09 结果原子，禁止任何形式的语义软化：

❌ **下列措辞全部禁止**（每一条都已是历史事故里出现过的反面教材）：
- "X/Y 核心通过，Z 项非核心失败"
- "对使用没影响" / "不影响主流程" / "暂不影响日常使用"
- "基本完成" / "大部分就绪" / "主要功能可用" / "核心可用"
- 自行加"是否影响使用"列
- 把 ✗ 重新分级为"绿/黄/红"或"P0/P1/P2"

✓ **正确做法**：

1. 把 09 输出的 ✗ 行 + FIXES 列表**原样**转给用户（不增、不删、不重新分类）
2. 告诉用户修复后**他再在终端跑一次** 09（不是 AI 在 Claudian 跑）：

   ```bash
   bash ~/Documents/IP知识库/.claude/skills/guide/scripts/09-verify-setup.sh
   ```

3. 用户反馈 exit code = 0 后才进入"完成"

---

## §4. 与其他 skill 的边界

| 场景 | 不走本 flow，走哪 |
|---|---|
| "更新一下索引" / "重建索引" | qmd-maintain skill |
| "新建项目" | project-init skill |
| "qmd 装好了，但 brainstorm 还是说找不到对标" | qmd-maintain skill 排查 collection / embed 状态 |
| "配置飞书" / "导入飞书文档" / "auth login 报错" | lark-shared skill |
| "我想换个嵌入模型" | 不做，告知"当前架构强制 Qwen3，换模型需要改 .mcp.json + 重 embed 全部文档" |

---

## §5. 文件清单

```
.claude/skills/guide/
├── SKILL.md           ← 路由"初始化"等关键词到本文件
├── setup-flow.md      ← 你正在看的这里
└── scripts/
    ├── lib.sh                ← 公共：颜色输出 / shell env 探测 / 幂等写 .zshenv
    ├── 01-base-tools.sh      ← python3 / sqlite3 / curl
    ├── 02-obsidian-cli.sh    ← Obsidian CLI 验证 + PATH 兜底
    ├── 03-bun.sh             ← Bun 运行环境
    ├── 04-qmd-cli.sh         ← QMD CLI
    ├── 05-shell-env.sh       ← QMD_EMBED_MODEL 持久化
    ├── 06-qmd-index.sh       ← collection + embed + 维度校验 + reranker
    ├── 07-verify-hook.sh     ← SessionStart hook JSON 验证
    ├── 08-lark-cli.sh        ← @larksuite/cli + Skills
    └── 09-verify-setup.sh    ← 客观验收 checklist（最终把关，全 ✓ 才许给完成汇报）

使用指南/
├── 快速开始.md         ← 用户视角的初始化总览（人看的）
└── 飞书集成指南.md     ← 飞书认证流程（lark-shared 触发后参考）

修改的家目录文件：
~/.zshenv（zsh 用户；bash → ~/.bashrc，fish → ~/.config/fish/conf.d/qmd-env.fish）
  ← 05 写入 QMD_EMBED_MODEL / QMD_GENERATE_MODEL
  ← 02 兜底场景下追加 Obsidian.app/Contents/MacOS PATH
  ← 03 兜底场景下追加 BUN_INSTALL PATH
  ← 01 兜底场景下追加 brew shellenv（仅 Apple Silicon）

  统一写「所有 shell 进程都读」的 env 文件，AI Bash tool 起的非交互 shell 也能拿到，
  避免「终端测试通过、AI 跑翻车」的最难调试故障（详见 lib.sh::detect_shell_env 注释）。
~/.cache/qmd/
  ← 06 创建索引数据库 + 模型缓存（~1.2GB）
```
