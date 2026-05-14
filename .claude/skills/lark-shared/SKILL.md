---
name: lark-shared
version: 1.0.0
description: "飞书/Lark CLI 共享基础：应用配置初始化、认证登录（auth login）、身份切换（--as user/bot）、权限与 scope 管理、Permission denied 错误处理、安全规则。当用户需要第一次配置(`lark-cli config init`)、说『配置飞书』『帮我配置飞书』、使用登录授权(`lark-cli auth login`)、遇到权限不足、切换 user/bot 身份、配置 scope、或首次使用 lark-cli 时触发。"
---

# lark-cli 共享规则

本技能指导你如何通过lark-cli操作飞书资源, 以及有哪些注意事项。

## 配置初始化

首次使用需要在 `~/.lark-cli/` 下生成应用配置。**有两条路径，默认走 A（用户终端自助）**：

| 路径 | 触发条件 | 流程 |
|---|---|---|
| **A（默认 ★）** | 检测到未配置 / 用户说"帮我配置飞书"但**没**给 App ID / Secret | **引导用户去系统终端**跑 `lark-cli config init --new`，由飞书页面引导他创建智能体应用 + 授权 |
| **B（兜底）** | 用户在 chat 里**主动**发来 App ID + App Secret（说明他已自建好应用、想 AI 接管） | AI 用 stdin pipe 非交互方式跑 config init，AI 把 verification_url 转给用户 |

### 路径 A（默认）：引导用户在系统终端自助

**当你判断需要配置飞书时**（场景：用户首次让你做飞书相关操作、`lark-cli config show` 报无配置、用户主动说"配置飞书"但没给凭证），**不要自己跑任何 `lark-cli config init` 命令**，按下面格式引导用户：

> 你还没配置飞书。请打开 Mac 自带的「终端」应用（**不是** Claudian 里跑——要用系统终端，Cmd+空格 搜「终端」），粘贴这一行回车：
>
> ```bash
> lark-cli config init --new
> ```
>
> 终端会打印一段授权链接和 user code，按提示在浏览器里完成应用创建和授权（飞书页面会一步步引导你，选「智能体」形态、勾选所需 scope）。完成后回来跟我说"飞书配置好了"，我重试你刚才的请求。

等用户回复「飞书配置好了 / 配好了 / 授权完成」等措辞后，**继续做用户原本的请求**（导入文档、创建文档等）。

**关键约束**：
- ❌ 不要自己 background `lark-cli config init --new` —— 这条命令会阻塞等待用户在浏览器完成，让 AI 跑要绕一圈处理 verification_url + Await pattern，体验远不如用户直接在终端看 URL
- ❌ 不要因为"用户没主动提到 appId/secret"就主动追问他要这两个值 —— 路径 A 根本不需要
- ❌ 不要把 `lark-cli config init --new` 误写成 `npx @larksuite/cli install`（后者是装机 wizard，会重复跑 npm 安装步骤、对已装环境而言是浪费时间）

### 路径 B（兜底）：用户主动提供 App ID + Secret

**仅当用户主动在 chat 里发来 App ID + App Secret**（例如他企业已有自建应用、想复用），才走下面的 stdin pipe 流程：

1. **非交互方式发起配置**（secret 通过 stdin 传入，避免出现在进程列表 / shell 历史）：

   ```bash
   # 用 background 方式跑（block_until_ms: 0），命令会阻塞等待用户在浏览器完成授权
   printf '%s' '<appSecret>' | lark-cli config init --new --app-id '<appId>' --app-secret-stdin --brand feishu
   ```

2. **等待 verification_url 出现再读输出**：命令启动后到 URL 输出有 1-3 秒延迟，立即读会读到空。用 `Await` 工具的 `pattern: 'verification_url'` 等待出现，或 `block_until_ms: 5000` 后再读 terminal 文件
3. 从输出中提取 `verification_url` 和 `user_code`，按下面格式告知用户：

   > 应用配置已发起，请点击链接完成授权：
   > **授权链接**：`verification_url`
   > 用户码（页面上需填写）：`user_code`

4. **等待用户授权完成**：用户告知"授权完成"后，按以下两种情况处理：
   - **用户当时附带了业务请求**（如"配完后导入这个文档"）→ 重试该原始请求
   - **用户只是单纯配置**（无附带任务）→ 简短告知"飞书已配置好"，**不要**再发起新的 lark-cli 命令

#### 路径 B 的禁止项

- ❌ 不得直接跑 `lark-cli config init --new`（不带 `--app-id` 时命令会进入交互式 prompt 等待 stdin 输入 appId/secret，但 background 方式无法响应交互，会卡死）—— 注：这是路径 B 里 AI 跑的禁止项；路径 A 让用户在系统终端跑的就是这条命令，因为系统终端是交互式的，行为不同
- ❌ 不得用 `--app-secret '<value>'` 把 secret 作为命令行参数（会出现在进程列表 / `ps` 输出 / shell 历史）
- ❌ 不得在 chat 中复述 / 回显用户提供的 App Secret，也不得在 `printf '%s' '...'` 之外的任何位置写出 secret 明文

> 💡 上述 `printf '%s' '<secret>' | lark-cli ...` 的 stdin pipe 方式**不违反**下文「安全规则」段的"禁止输出密钥到终端明文"——那条规则约束的是 stdout/stderr 的复述输出（如 `echo $secret`、把 secret 写进给用户看的回复），不约束作为命令输入的 stdin pipe。这是路径 B 唯一安全的非交互配置方式。

## 认证

### 身份类型

两种身份类型，通过 `--as` 切换：

| 身份 | 标识 | 获取方式 | 适用场景 |
|------|------|---------|---------|
| user 用户身份 | `--as user` | `lark-cli auth login` 等 | 访问用户自己的资源（日历、云空间等） |
| bot 应用身份 | `--as bot` | 自动，只需 appId + appSecret | 应用级操作,访问bot自己的资源 |

### 身份选择原则

输出的 `[identity: bot/user]` 代表当前身份。bot 与 user 表现差异很大，需确认身份符合目标需求：

- **Bot 看不到用户资源**：无法访问用户的日历、云空间文档、邮箱等个人资源。例如 `--as bot` 查日程返回 bot 自己的（空）日历
- **Bot 无法代表用户操作**：发消息以应用名义发送，创建文档归属 bot
- **Bot 权限**：只需在飞书开发者后台开通 scope，无需 `auth login`
- **User 权限**：后台开通 scope + 用户通过 `auth login` 授权，两层都要满足


### 权限不足处理

遇到权限相关错误时，**根据当前身份类型采取不同解决方案**。

错误响应中包含关键信息：
- `permission_violations`：列出缺失的 scope (N选1)
- `console_url`：飞书开发者后台的权限配置链接
- `hint`：建议的修复命令

#### Bot 身份（`--as bot`）

将错误中的 `console_url` 提供给用户，引导去后台开通 scope。**禁止**对 bot 执行 `auth login`。

#### User 身份（`--as user`）

```bash
lark-cli auth login --domain <domain>           # 按业务域授权
lark-cli auth login --scope "<missing_scope>"   # 按具体 scope 授权（推荐,符合最小权限原则）
```

**规则**：auth login 必须指定范围（`--domain` 或 `--scope`）。多次 login 的 scope 会累积（增量授权）。

#### Agent 代理发起认证（推荐）

当你作为 AI agent 需要帮用户完成认证时，**必须使用 `--no-wait`** 立即获取授权链接，再明确告知用户：

```bash
# 第一步：立即获取授权 URL（不阻塞，立即返回）
lark-cli auth login --scope "<missing_scope>" --no-wait
```

从返回 JSON 中提取 `verification_url` 和 `user_code`，以如下格式告知用户：

> 需要补充飞书授权，请点击链接完成授权，完成后告诉我：
> **授权链接**：`verification_url`
> 用户码（页面上需填写）：`user_code`

用户确认完成后，重试原始请求。

**禁止**：
- 不得将不带 `--no-wait` 的 `auth login` 放入 background（会阻塞等待，用户看不到授权链接）
- 不得在未告知用户授权链接的情况下静默等待


## 更新检查

lark-cli 命令执行后，如果检测到新版本，JSON 输出中会包含 `_notice.update` 字段（含 `message`、`command` 等）。

**当你在输出中看到 `_notice.update` 时，完成用户当前请求后，主动提议帮用户更新**：

1. 告知用户当前版本和最新版本号
2. 提议执行更新（CLI 和 Skills 需要同时更新）：
   ```bash
   npm update -g @larksuite/cli && npx skills add larksuite/cli -g -y
   ```
3. 更新完成后提醒用户：**退出并重新打开 AI Agent**以加载最新 Skills

**规则**：不要静默忽略更新提示。即使当前任务与更新无关，也应在完成用户请求后补充告知。

## 安全规则

- **禁止输出密钥**（appSecret、accessToken）**到 stdout/stderr 或回复给用户**——例如 `echo $appSecret`、在 chat 回复中复述 secret、把 secret 写进给用户看的总结。**stdin pipe（如 `printf '%s' '<secret>' | lark-cli ... --app-secret-stdin`）不在此约束范围**，那是 lark-cli 唯一安全的非交互入参方式（详见上文「配置初始化」段）
- **写入/删除操作前必须确认用户意图**。
- 用 `--dry-run` 预览危险请求。
