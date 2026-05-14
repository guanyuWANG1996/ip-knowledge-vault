---
title: Cursor 接入指南
tags: [指南, Cursor, 增量能力]
---

# Cursor 接入指南

> **本文档定位**：在 Obsidian + Claudian 主流程**已经能用**的基础上，**可选** + **完全独立**地接入 Cursor，作为 AI 大脑的另一个入口。
>
> **不替代** Claudian——Cursor 是相对于 Claudian 体验的增量补充（更强的 Agent 能力、plan 模式、多窗口、图片上传），但 Claudian 在轻量旁路对话场景仍然有价值。
>
> **跟谁说话**：本文档**给用户看**（不是给 AI 看）。你跟着 5 步走完就能用上 Cursor。

---

## 这个能力是什么 / 解决什么问题

Claudian 是 Obsidian 内嵌的 AI 对话插件，体验上的局限：

- 不支持图片上传
- 右侧栏视图偏小
- 缺 plan 模式 / 多窗口 / 沉浸式对话
- skill 虽然能调起，但缺乏可视化反馈

Cursor 是独立的 Agent IDE，能力上是 Claudian 的超集——**所有这些局限都解决了**，而且能直接复用 vault 里已有的 skill + CLAUDE.md 路由协议 + QMD 检索（通过本指南最后的"接入命令"打通）。

> 详细对比和决策背景见 [[架构理念]]（如有补充）。

---

## 前置条件

跟着本指南操作前，请先确认：

- [ ] **Obsidian + Claudian 已可用**：能在 Obsidian 里跟 AI 对话、跑 brainstorm / script-create 等 skill（没完成请先回 [[快速开始]]）
- [ ] **VPN 已就绪**：有美 / 新加坡 / 日本节点（**不要用香港节点**——同样受限）
- [ ] **Cursor Pro 账号**：$20 USD/月，国内可用支付宝支付（详见后文 Step 1）

---

## Step 1：装 Cursor + 登录 Pro 账号

### 1.1 下载安装

去 [cursor.com](https://cursor.com) 下载对应系统版本（macOS / Windows），双击安装。**国内直连可下载，不需要 VPN**（注意：下载不需要 VPN，**调模型才需要**——见 Step 2）。

### 1.2 注册账号 + 订阅 Pro

- 注册：用邮箱即可，**不需要海外手机号**
- 订阅 Pro：在 Cursor 网页版 / app 进入 Settings → Billing → Subscribe → **找到「Alipay」选项**（默认隐藏在"其他支付方式"里）→ 跳转支付宝授权免密代扣
- 完成后 Settings 显示 `Pro Plan` 即成功

> 完整支付细节（地址怎么填、节点怎么选、避坑）：本指南这块就不展开了，跟着支付页面的提示操作即可。

### 1.3 登录 Cursor app

打开 Cursor app → Sign In → 用刚才订阅 Pro 的邮箱登录。

**验证 Pro 状态**：Cursor app 左下角设置齿轮 → Settings → 看到 `Pro Plan` 字样即可。

---

## Step 2：开 VPN + 调一个 Cursor 网络设置

Cursor 调 Claude / GPT 时会检测出口 IP——中国大陆 IP 会被拒（报 `Model not available. This model provider doesn't serve your region`）。开 VPN + 一个网络模式切换就能解决。

### 2.1 开 VPN

- ✅ 选美国（最好美西，如 LA / SF） / 新加坡 / 日本节点
- ❌ 不要选香港节点（同样受限）
- ✅ 确认 VPN 工具的「**系统代理**」模式是开启的（Clash / V2Ray 等默认就开，但有时被关掉）
- ⚠️ **不要开 TUN 模式**——TUN 会全局劫持流量，导致飞书 CLI 等国内 API 命令异常
- ℹ️ 如果你已经先打开了 Cursor 才开 VPN，需要 `Cmd + Q` 完全退出 Cursor 再重新启动

### 2.2 ⭐ 把 Cursor 的 HTTP 协议从 HTTP/2 降到 HTTP/1.1（强烈推荐）

**为什么必做**：Cursor 默认走 HTTP/2，**但国内绝大多数 VPN 工具（Clash / V2Ray / Surge 等）不接管 HTTP/2 流量**——导致 Cursor 请求绕过代理直接走默认网络，被识别为中国 IP，报 region not supported。

操作步骤：

1. Cursor 左下角齿轮 → `Settings` → 左侧导航选 **`Network`**
2. 看 **`HTTP Compatibility Mode`** 那一项，下拉框从 `HTTP/2` 改成 `HTTP/1.1`
3. `Cmd + Q` 完全退出 Cursor 再启动

> Cursor 在这个设置下面自己也明说：「In some corporate proxy and VPN environments, the compatibility mode may need to be lowered.」——这就是为国内 VPN 用户预留的兼容入口。

跑通直接进 Step 3。如果 Step 5 验证仍报 `region not supported`，看本指南最后「出问题怎么办」的「问题 1」按序排查更深层原因（DNS 泄露 / 账户 region 缓存等）。

---

## Step 3：在终端跑 2 行命令，让 Cursor 看懂这个 vault

Cursor 默认不读 `CLAUDE.md`，需要建一个 `AGENTS.md` 软链让它透明读到 CLAUDE.md 协议；MCP 配置也要桥接一份给 Cursor。

**好消息**：Cursor 原生支持 `.claude/skills/` 目录作为兼容路径，**14 个 skill 不需要任何软链**，开箱即用。

**软链 = 文件系统的指针**：Cursor 读 `AGENTS.md` 时被透明转发到 `CLAUDE.md`，**不是复制，零份维护**。未来 CLAUDE.md 更新了，Cursor 那边自动跟着变。

### 3.1 打开终端

- macOS：`Cmd + 空格` → 输入 `Terminal` → 回车
- Windows：开始菜单搜 `PowerShell` → 打开

### 3.2 进入 vault 目录

**修改下面命令的路径为你本机 vault 的实际位置**，比如 `~/Documents/IP知识库`：

```bash
cd ~/Documents/IP知识库
```

> 不确定 vault 在哪？在 Obsidian 里：左下角设置齿轮 → 关于 → 看 "Vault location" 字段。

### 3.3 跑 2 行命令创建软链

```bash
ln -s CLAUDE.md AGENTS.md
mkdir -p .cursor && ln -s ../.mcp.json .cursor/mcp.json
```

每行做了什么：

| 命令 | 作用 |
|---|---|
| `ln -s CLAUDE.md AGENTS.md` | 让 Cursor 读到 CLAUDE.md 的路由协议（Cursor 默认找 AGENTS.md） |
| `mkdir -p .cursor && ln -s ../.mcp.json .cursor/mcp.json` | 让 Cursor 用 QMD MCP 检索（继承 Claudian 用的 qmd 配置） |

> 💡 **为什么不用为 skills 建软链**：Cursor 原生兼容 `.claude/skills/` 目录，自动发现 14 个 skill。早期版本曾尝试软链方案，但 Cursor 对 symlinked skills 目录在重启后有识别 bug，所以**直接利用兼容路径更稳**。

### 3.4 验证软链创建成功

跑：

```bash
ls -la AGENTS.md .cursor/
```

应该看到类似输出：

```
AGENTS.md -> CLAUDE.md
.cursor/mcp.json -> ../.mcp.json
```

带 `->` 箭头就是软链已建立。如果某一项没出现箭头，重新跑对应命令即可（`ln -s` 是幂等的，重复跑不会破坏现有文件——如果已经存在会提示 `File exists`，可以忽略）。

---

## Step 4：在 Cursor 里打开 vault + 启用 MCP

### 4.1 打开 vault

打开 Cursor app → `File` → `Open Folder` → 选你的 IP 知识库文件夹

**第一次打开会询问"是否信任此项目"，必须选 `Trust`**——否则 AGENTS.md、MCP 配置都不会加载（信任授权只问一次）。

### 4.2 ⚠️ 手动启用 qmd MCP（必做，不做后面就没法做语义检索）

Cursor 出于安全考虑，**默认把所有 MCP 服务器设为 disabled**——即使 `.cursor/mcp.json` 配置正确，也要在 UI 里手动启用一次。

操作步骤：

1. Cursor 左下角点齿轮 → `Settings` → 左侧导航选 `Tools & MCPs`
2. 在 `Installed MCP Servers` 区找到 **`qmd`** 一行
3. **点击右侧的 toggle 开关**，从灰色切换到**绿色**
4. 启用成功后 `qmd` 下面会从"Disabled"变成"Running"或显示工具列表

> ⚠️ 如果切换开关后状态变红或报错（"Failed to start"），通常是 PATH 问题——Cursor 找不到 `qmd` 命令。按本指南末尾「出问题怎么办」→「Layer 4 排查」第 1 条改 `.mcp.json` 用 qmd 的绝对路径。

### 4.3 启用 qmd 后必须新开一个对话

⚠️ **关键**：MCP 工具列表是**会话级注入**的——你启用 qmd 后，**当前已经在跑的对话拿不到新工具**。

必须：

- `Cmd + N`（或点右上角"+"）开一个全新的 chat / agent 对话
- 在新对话里 qmd MCP 工具才会被 AI 看到

### 4.4 设置默认模型为 Auto

右下角模型切换器 → 选 `auto` —— 后续日常对话都是这个，写脚本时再切 Claude（详见下方「该用哪个模型」）。

### 4.5 ⭐ 开启 YOLO 模式（推荐，让内容创作更沉浸）

Cursor 默认对每个工具调用（Read / Grep / Shell / MCP 检索 / 写文件）都会弹窗询问"是否允许执行"——这对编程场景是安全保护，但对**内容创作场景非常打断节奏**。

操作步骤：在主对话框旁的状态栏找到 **YOLO** 切换开关（按钮形式或 Settings → Agents → Auto-Run 也能改）→ 切到**开启**。

开启后：
- ✅ AI 自由调 Read / Grep / qmd 检索 / 写文档，**不再弹窗询问**
- ✅ 体验接近 Claudian 那种"直接对话直接干活"
- ⚠️ AI 偶尔会创建临时文件或调用 `obsidian create`——定期看看 vault 有没有意外文件即可
- ⚠️ 真的不放心某次操作时可以 `Cmd + .` 临时中断

**对内容创作场景风险评估**：基本可以放心开——AI 主要操作是 `obsidian create` / `Read` / `qmd query` 这类低危动作，没有"删除一切"的高危场景。

---

## Step 5：验证配置成功（分层验证，按顺序跑）

### Layer 1：基础环境验证（30 秒）

**目的**：确认 Cursor 能联通 Claude 模型，VPN 代理生效。

1. 在 Cursor 右下角点开模型切换器 → 选择 `claude-4.6-sonnet`（或类似的 Claude 主力模型）
2. 在 Cursor 主对话框（右上角侧栏）输入：`Hello`
3. **预期**：AI 正常回复一句话（任意内容）
4. **报错 `Model not available. This model provider doesn't serve your region`** → VPN 没生效，看本指南末尾的「出问题怎么办」→「问题 1」按顺序排查（多数情况是没启用 VPN 的"系统代理"模式或没重启 Cursor）

### Layer 2：vault 适配层验证（1 分钟）

**目的**：确认 Cursor 读到了 CLAUDE.md 路由协议。

在 Cursor 对话框输入：

```
你是谁？你的设计原则是什么？
```

**预期**：AI 回复中应该出现"IP 内容创作知识库""资深内容策略顾问""中文优先""有人味""尊重 Vault 结构"等 CLAUDE.md 里定义的角色信息。

**如果回复像通用 GPT/Claude 那样泛泛而谈** → Cursor 没读到 AGENTS.md：

- 检查软链是否建立成功：`ls -la AGENTS.md` 看到 `AGENTS.md -> CLAUDE.md` 即可
- 检查 Cursor 是否信任了项目：Settings → Project → 查看是否 trusted

### Layer 3：Skills 能被召唤验证（2 分钟）

**目的**：确认 Cursor 识别到了 `.claude/skills/` 下的 14 个 skill。

在 Cursor 对话框依次试：

| 输入 | 预期触发的 skill | 预期看到 |
|---|---|---|
| `指南` | guide | 一个 5 行左右的精简欢迎页 + "想看完整能力地图就说『能力总览』" |
| `看看库里最近的对标` | brainstorm + qmd | AI 用 QMD 检索对标收集，给出综述列表 |
| `分析一下大师姐的偏好` | preference-analyze | AI 提示要读所有定稿脚本，问你是否开始 |

**如果 AI 回复像通用助手没调 skill** → Cursor 没识别到 `.claude/skills/`：

- 确认目录存在：`ls .claude/skills/` 应该列出 brainstorm / script-create 等 14 个目录
- 退出 Cursor 重新打开 vault（Cursor 启动时一次性扫描 skill）
- 检查 Cursor 是否信任了项目：`Cmd + Shift + P` → `Workspace: Manage Workspace Trust`

### Layer 4：QMD 检索工作验证（1 分钟）

**目的**：确认 MCP 配置生效，AI 能用 QMD 检索。

⚠️ **前置**：必须在 Step 4.2 启用 qmd 后**新开一个对话**做这个测试（MCP 工具是会话级注入，已开对话拿不到新启用的 MCP）。

在新对话框输入：

```
帮我查一下知识库里有没有关于「开场钩子」的方法论文档
```

**预期**：AI 调用 QMD MCP（你能在 Cursor 工具调用日志里看到 `mcp__qmd__search` 之类的调用），返回若干文档片段。

**如果 AI 说"我没有检索工具"或检索不到结果**：

按以下顺序排查（多数是第 1 步 PATH 问题）：

1. **最常见：Cursor 找不到 qmd 命令**——Cursor 从 Dock 启动时不读 shell PATH。修复：

   ```bash
   # 终端跑这条，看 qmd 的绝对路径
   which qmd
   # 比如返回 /opt/homebrew/bin/qmd
   ```

   然后改 `.mcp.json` 把 `"command": "qmd"` 改成完整路径，例如 `"command": "/opt/homebrew/bin/qmd"`。
   - 这个改动**同时影响 Claudian 和 Cursor**，对两边都生效，无副作用
   - 改完在 Cursor 里 `Cmd + Shift + P` → `MCP: Reload Servers`

2. **MCP 服务是否真的加载**：`Cmd + Shift + P` → `MCP: List Servers`，看 qmd 是否在列且状态绿
3. **qmd CLI 本身能否工作**：终端跑 `qmd --version` 应返回版本号；不行的话回 [[快速开始]] 重跑初始化
4. **检查软链**：`cat .cursor/mcp.json` 应该输出 qmd 配置（软链跟随到 .mcp.json 的内容）

---

## 出问题怎么办

### 问题 1：Cursor 调 Claude 报 region not supported

**按以下顺序排查，多数情况第 1-2 步就解决**：

**Step 1. 确认 VPN 状态**

- VPN 真的在跑（看 VPN 工具图标是否绿色 / 已连接状态）
- 节点选的是美 / 新 / 日，**不是香港**
- 完全退出 Cursor（`Cmd + Q`）再重新打开

**Step 2. 检查 VPN 的"系统代理"模式是否启用**

VPN 默认会启用系统代理，但有时被关掉。检查方式：

- macOS：系统设置 → 网络 → 高级 → 代理 → 看 HTTP/HTTPS 代理是否显示 `127.0.0.1:7890`（或你 VPN 的端口）
- 如果没启用：去 VPN 工具的菜单里勾选"系统代理"或"Set as system proxy"

**Step 3. ⭐ 把 HTTP Compatibility Mode 改成 HTTP/1.1（最有效的兜底）**

很多 VPN 工具**不接管 HTTP/2 流量**——Cursor 默认走 HTTP/2，导致请求绕过代理直连，被识别为中国 IP。

操作步骤：

1. Cursor 左下角齿轮 → `Settings` → 左侧导航选 **`Network`**
2. 看 **`HTTP Compatibility Mode`** 那一项，下拉框从 `HTTP/2` 改成 `HTTP/1.1`
3. `Cmd + Q` 完全退出 Cursor 重启

> Cursor 在这个设置下面自己也写了：「In some corporate proxy and VPN environments, the compatibility mode may need to be lowered.」——这就是为国内 VPN 用户预留的兜底入口。

**Step 4. 跑 Network Diagnostics 看具体哪不通**

仍然不行的话，在同一个 `Settings → Network` 页面：

- 点 **`Network Diagnostics → Run Diagnostic`** 按钮
- Cursor 会列出哪些必需域名通 / 不通
- 把报告发给同事或贴回 [[Cursor 接入指南]] 排障 issue 收集，能精准定位 DNS / 路由 / 域名级别的问题

**Step 5. 换节点 / 处理 DNS 泄露（更深层问题）**

- 节点偏好：**美西 > 新加坡 > 日本**，避开**香港**（被 Anthropic 判定受限）和"中转/商业线路"标签的节点
- VPN 工具里启用：**"DNS 代理"** / **"DoH（DNS over HTTPS）"** / 自定义 DNS `8.8.8.8` 或 `1.1.1.1` —— 防止 DNS 仍走国内运营商泄露真实 region

**Step 6. 终极方案：清缓存 + 重新登录**

如果以上都失败，可能是账户被打上了 "China region" 标签：

1. Settings → Account → Sign Out
2. 保持 VPN 开 + 美西节点
3. 终端跑：
   ```bash
   rm -rf ~/Library/Application\ Support/Cursor/Cache/
   rm -rf ~/Library/Application\ Support/Cursor/Code\ Cache/
   ```
4. 重启 Cursor，重新登录 Pro 账号——此时 Cursor 服务端会基于美国 IP 重新判定 region

### 问题 2：飞书 CLI 在 Cursor 启动后不工作

VPN 开了 TUN 模式导致飞书 API 走了代理被阻断 → 关掉 TUN，只开"系统代理"或"规则代理"模式即可（Cursor 那边走 JSON 配置接管代理，飞书 CLI 走系统直连）。

### 问题 3：Skills 在 Cursor 里召唤不起来

按顺序检查：

1. `.claude/skills/` 目录里有 14 个 skill 子目录：`ls .claude/skills/` 应列出 brainstorm / script-create 等
2. Cursor 是否信任项目：`Cmd + Shift + P` → `Workspace: Manage Workspace Trust`
3. 完全退出 Cursor 重启（Cursor 启动时一次性扫描 skill）
4. 在 Cursor 主对话框直接输入 skill 触发词（"找一下对标""做偏好分析"等）

---

## 该用哪个模型（一眼能懂）

Cursor Pro $20/月 实际有两套独立池子：

| 任务 | 用哪个模型 | 怎么切 | 哪个池子 |
|---|---|---|---|
| **日常任务**（brainstorm / 起标题 / 偏好分析 / 检索 / 普通对话） | **Auto** | 不用切，默认就是 | Auto+Composer 池（额度慷慨） |
| **写脚本初稿 / 重大迭代** | **Claude 4.6 Sonnet** | 右下角模型切换器 → 选 `claude-4.6-sonnet` | $20 API 池 |

**核心一句话**：默认挂 Auto，写脚本切 Sonnet。内容创作只有「脚本环节」才吃模型能力，其他任务 Auto 完全够用。

### 触限后怎么办

两个池子独立计算，**用 Auto 不消耗 $20，用 Sonnet 不消耗 Auto 池**。

- **$20 API 池用完** → Sonnet 等 frontier 模型暂停 → 切回 Auto 继续日常任务
- **Auto 池触限**（罕见，重度用户才碰到）→ 编辑器弹提示，选 pay-as-you-go 或升级 Pro+
- 月产 10-15 篇脚本的体量下，两个池基本月底都有富余

### 怎么查看实时用量

两个入口任选其一：

| 入口 | 怎么进 | 适合 |
|---|---|---|
| **网页 Dashboard**（信息最全） | 浏览器打开 [cursor.com/dashboard](https://cursor.com/dashboard) → 看 `Usage` 区块 | 想看历史曲线 / 各模型分别消耗 / 月度趋势 |
| **Cursor 内 Settings**（最快捷） | 左下角齿轮 → `Settings` → `Plan & Usage` | 日常快速扫一眼"还剩多少" |

**关键字段速读**：

- **`Used`**：本月已消耗的 API 池金额（如 $7.32 / $20）
- **`Resets on`**：下次清零日期（按你订阅日算，比如订阅日是 1 月 15 日，每月 15 日清零）
- **`Auto + Composer`**：Auto 池消耗情况（通常显示为"Generous limits"而非具体数字）
- **`Per-model breakdown`**：各个模型分别花了多少（看是不是 Sonnet 用太多了）

**建议查看频率**：

- 每周看一次：1 分钟扫一眼数字，心里有数
- 月底前 3 天：看一次确认是否够撑到 reset
- 看到 `Used` 接近 $15 时：开始有意识地把日常任务挂回 Auto

**早期预警信号**：

- 用 Sonnet 时 Cursor 右下角出现黄色警告条 = 你已经用了 80%+ 的 $20 池
- 网页 dashboard 上有进度条 / 圆环图直观显示百分比

---

## 沉浸式工作流：用 Agents Window

Cursor 3.0（2026 年 4 月）推出 **Agents Window**——这是 Cursor 的"agent 优先"主界面，**正是把 Cursor 体验从 Claudian 那种小侧栏拉满成沉浸式 AI 工作台的关键**。

### 怎么进入

Cursor 右上角点 **「Agents Window」** 按钮（或快捷键 `Cmd + E`）→ 进入 Agents Window 模式。

界面会变成：
- **左侧栏**：所有 agent 会话列表（local + cloud + 之前开过的）
- **主区**：当前选中 agent 的对话视图（全屏沉浸）
- **顶部**：可以「+ New Agent」开新会话，或拖拽分屏（v3.1 Tiled Layout）

### 内容创作场景的 3 条最佳实践

**1. 用 Plan Mode 先想再写**

写脚本初稿、做对标分析这类多步任务，**先按 `Shift + Tab` 进入 Plan Mode**——AI 会先研究相关文件、回问澄清、给你一份执行计划，确认后再开始动手。

> 对你的工作流尤其有价值：script-create 这种 8-15 轮迭代任务，先给计划能避免"AI 跑歪了，你回头改正方向白花一遍 token"。

**2. 多 Agent 并行（v3.1 Tiled Layout）**

把视图分割成多个 pane，同时跑多个 agent。典型场景：

| Pane 1 | Pane 2 | Pane 3 |
|---|---|---|
| brainstorm：找下周选题方向 | script-create：迭代上周的稿子 | preference-analyze：批量分析 IP 风格 |

3 个任务并行，**等 brainstorm 跑检索的时候不用闲着**，切到 Pane 2 继续改稿。

操作方式：在 Agents Window 把 sidebar 里的 agent 拖到主区不同位置，会自动分屏。

**3. 让 Agent 自己找文件，不要手动 tag**

Cursor 的 agent 有强语义检索能力（项目里有 QMD MCP 强化了这点）——**别养成习惯每次都 `@对标收集/xxx.md` 手动 tag**，让 agent 自己去 QMD 检索。

例外：**已经知道精确文件**（"基于 @项目_大师姐/脚本/xxx.md 这版迭代"）才需要 tag。

### Agents Window vs 普通侧栏 Chat

| 维度 | Agents Window（推荐） | 普通侧栏 Chat |
|---|---|---|
| 视图占比 | 全屏沉浸（接近 Claudian 想做但做不到的） | 右侧细条 |
| 多任务 | ✅ Tiled 并行 | ❌ 一次只一个 |
| Plan Mode | ✅ 原生支持 | ⚠️ 部分支持 |
| 会话历史 | 侧栏统一管理 | 散乱在 tab |
| 适合 | **内容创作主战场** | 临时小问题 |

**建议**：合作伙伴打开 Cursor 后**默认就在 Agents Window 模式工作**——只有真正"边写文件边问个小事实"才回退到普通侧栏。

---

## 进阶：Cursor 和 Claudian 的分工建议

不需要在两者之间做"非此即彼"选择——保留 Claudian 作为旁路入口，Cursor 做主力 Agent，两者共享同一份 vault、同一套 skill、同一份 CLAUDE.md。

| 场景 | 推荐入口 | 理由 |
|---|---|---|
| 写脚本 / 多轮迭代 | **Cursor** | plan 模式 + 沉浸式视图 + 多窗口能并行多个任务 |
| 对标分析 / brainstorm | **Cursor** | 图片上传方便贴对标截图 + plan 模式预先看大纲 |
| 偏好分析 / 跨脚本批量处理 | **Cursor** | Agent 能力强，多步工具调用稳定 |
| 边写笔记边问个小问题 | **Claudian** | 不用切窗口、轻量、零启动延迟 |
| 飞书文档抓取 / 入库 | **Claudian** 或 **Cursor** 都行 | feishu-to-obsidian skill 两边都能调 |
| 离线 / 无 VPN 环境 | **Claudian** | Cursor 离不开 VPN，Claudian + MiniMax 国内直连 |

---

## QMD 与 Cursor 自带检索的关系

> **简答**：互补，不冲突。QMD 是 vault 的中文语义检索专精引擎，Cursor 自带的 Grep / Codebase Index 是通用底座，AI 会自动按场景挑工具，你不用手动决定。

### 三个差异点

| 能力 | QMD | Cursor 自带 |
|---|---|---|
| **中文语义召回** | ✅ Qwen3-Embedding 中文专精 | ⚠️ Codebase Index 代码导向 |
| **Reranker 精排** | ✅ top 30 → top 3-5 二次重排 | ❌ 没有 |
| **跨 collection 聚合**（对标/项目/知识库分别索引） | ✅ 原生支持 | ❌ 全 vault 一锅烩 |

### 谁用什么

- **查方法论 / 找对标 / brainstorm 检索**：AI 会用 QMD（中文语义场景明显胜出）
- **找精确字符串 / 已知文件名**：AI 会用 Grep 或 Read（QMD 没必要）
- **检索代码 / 配置文件**：AI 会用 Cursor 自带（QMD 只索引 markdown）

**AI 会自动判断用哪个**，你不需要在指令里说"用 QMD"还是"用 Grep"。

---

## 后续：你可能想做的事

- **多设备同步**：本指南假设单机使用，跨设备同步 vault 需要额外的方案（Obsidian Sync / iCloud / Git）——未来补一篇专门指南
- **关掉 Claudian 节约资源**：完全切到 Cursor 后可在 Obsidian 设置里禁用 Claudian 插件，不影响其他能力
- **Cursor 进阶**：plan 模式、多 tab agent、computer use、自定义 .cursor/rules——这些是 Cursor 独有能力，详见 [Cursor 官方文档](https://cursor.com/docs)

---

> **本指南的边界**：仅覆盖"如何让 Cursor 看懂这个 vault"——Cursor 本身的功能教学不在本指南范围。
>
> 出问题或有改进建议，记得回来更新本文档。
