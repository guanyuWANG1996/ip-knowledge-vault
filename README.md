# IP 内容创作知识库

> Obsidian + Claude Code 构建的 IP 内容创作系统 —— 覆盖对标分析、选题脑暴、脚本创作、批量偏好沉淀的全链路。

## 核心能力

- **Obsidian Vault 三层架构** —— 项目档案 / 对标收集 / 通用偏好
- **12 个 AI Skill** —— `project-init` / `brainstorm` / `script-create` / `finalize` / `title-create` / `preference-analyze` 等覆盖创作全流程
- **QMD 语义检索** —— Qwen3 中文嵌入 + 重排序，完全离线运行
- **飞书集成** —— 文档抓取、云空间管理、评论协作

## 适用谁

- 内容创作者 / IP 运营者 / 知识工作者
- 已有内容方法论沉淀需求，想用结构化方式管理
- 愿意拥抱 Obsidian + Claude Code 的 AI 协作工作流

## 快速开始

```bash
git clone git@github.com:guanyuWANG1996/ip-knowledge-vault.git ~/Documents/IP知识库
```

用 Obsidian 打开 vault，在 [Claudian](https://github.com/YishenTu/claudian) 插件中对 AI 说 **「初始化」** —— AI 会接管整个环境配置流程（QMD 索引、shell 环境、lark-cli 等）。

详细安装步骤：[使用指南/快速开始.md](使用指南/快速开始.md)

## 文档地图

| 想了解什么 | 看这里 |
| --- | --- |
| 环境配置 + 第一个项目 | [使用指南/快速开始.md](使用指南/快速开始.md) |
| 12 个 AI Skill 各自能做什么 | [使用指南/能力总览.md](使用指南/能力总览.md) |
| 系统设计哲学 / 为什么这么搭 | [使用指南/架构理念.md](使用指南/架构理念.md) |
| 实战范例 + 用户故事 | [使用指南/用户故事与最佳实践.md](使用指南/用户故事与最佳实践.md) |
| 排障手册 | [使用指南/常见问题排障指南.md](使用指南/常见问题排障指南.md) |

## 系统要求

- macOS（充分测试），Windows / Linux 可能需额外适配
- [Obsidian](https://obsidian.md/) ≥ 1.4
- Node.js（QMD CLI 依赖，安装脚本会自动检测）

## License

[MIT](LICENSE) © 2026 guanyuWANG1996

## 反馈

欢迎在 [Issues](https://github.com/guanyuWANG1996/ip-knowledge-vault/issues) 提：使用问题、Bug、能力提案都可以。
