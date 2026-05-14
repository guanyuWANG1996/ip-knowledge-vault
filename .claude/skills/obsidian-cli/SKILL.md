---
name: obsidian-cli
description: 使用 Obsidian CLI 操作知识库笔记：搜索内容、读取文件、追加内容、管理属性和标签、浏览目录结构。当用户要求搜索知识库、查找笔记、读取某个文件、追加或更新笔记内容、查看标签/属性时触发。创建新文件请遵循 CLAUDE.md「文件创建强约束」段落。
---

# Obsidian CLI

使用 `obsidian` 命令操作当前 vault（IP知识库）。需要 Obsidian 保持打开状态。

> 多 vault 环境下，第一个参数指定目标：`obsidian vault="IP知识库" <command>`

## 文件读取

```bash
# 按名称读取（wikilink 模糊匹配）
obsidian read file="文件名"

# 按精确路径读取
obsidian read path="项目_XX博士/脚本/01_标题.md"
```

## 搜索

```bash
# 全文搜索
obsidian search query="关键词"

# 限定目录搜索
obsidian search query="关键词" path="知识库" limit=10

# 带上下文的搜索结果
obsidian search:context query="关键词"

# 统计匹配数量
obsidian search query="关键词" total
```

## 追加 / 前置内容

```bash
# 追加到末尾
obsidian append file="笔记名" content="\n\n## 新章节\n内容"

# 前置到开头
obsidian prepend file="笔记名" content="前置内容\n\n"
```

## 目录浏览

```bash
# 列出指定文件夹的文件
obsidian files folder="项目_XX博士/脚本" ext=md

# 列出所有文件夹
obsidian folders

# 统计文件数量
obsidian files folder="对标收集" total
```

## Frontmatter 属性管理

```bash
# 读取属性
obsidian property:read name="status" file="笔记名"

# 设置属性
obsidian property:set name="status" value="已完成" file="笔记名"
obsidian property:set name="platform" value="抖音" file="笔记名"
obsidian property:set name="reviewed" value="true" type=checkbox file="笔记名"

# 删除属性
obsidian property:remove name="属性名" file="笔记名"

# 查看 vault 所有属性
obsidian properties counts sort=count
```

## 标签

```bash
# 查看所有标签及数量
obsidian tags counts sort=count

# 查看特定标签下的笔记
obsidian tag name="对标" verbose
```

## 文件操作

```bash
# 移动文件
obsidian move file="笔记名" to="归档/"

# 重命名
obsidian rename file="旧名" name="新名"

# 查看反向链接
obsidian backlinks file="笔记名"
```

## 注意事项

- `file=` 按名称模糊匹配（无需路径和扩展名），`path=` 精确路径（从 vault 根目录）
- 值含空格必须加引号：`file="我的笔记"`
- 换行用 `\n`，Tab 用 `\t`
- **新建文件**：遵循 CLAUDE.md「文件创建强约束」段落（先 `obsidian create` 建空文件，再用编辑工具覆盖完整正文——对长文档别用 `content` 参数一次性写入）
