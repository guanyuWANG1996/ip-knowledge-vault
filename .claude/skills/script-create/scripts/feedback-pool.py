#!/usr/bin/env python3
"""
反馈池操作工具：脚本文件中「## 待迭代反馈池」区的高效追加 / 读取。

核心机制：依赖反馈池区段中的两行 HTML 锚点注释精确定位：
    <!-- feedback-pool-start：... -->
    <!-- feedback-pool-end -->
list items（- 开头）位于这两行之间。

子命令：
  append <md_path> <feedback_text>
      在 <!-- feedback-pool-end --> 之前插入一行 `- {feedback_text}`。
      毫秒级，T1 反馈累积阶段每条用户输入都调用一次。

  read <md_path>
      读取反馈池当前所有 list items（按追加顺序），原文输出（每行一条）。
      T2-4 阶段调用一次，把结果原样填入 v(n+1) callout 的「用户原话」段。

退出码：
  0   成功
  1   anchor 缺失（脚本格式异常 / 反馈池被破坏）
  2   文件不存在 / 读写错误
  3   参数错误

降级策略（由调用方处理）：append 失败 → AI 在 chat 简短提示
"用户本轮反馈未沉淀（不影响讨论继续）"，不阻塞用户；read 失败 → AI
回退到 Read 整个文件自己解析。
"""
from __future__ import annotations

import sys
from pathlib import Path

ANCHOR_START = "<!-- feedback-pool-start"
ANCHOR_END = "<!-- feedback-pool-end -->"


def append(md_path: Path, feedback: str) -> int:
    try:
        content = md_path.read_text(encoding="utf-8")
    except FileNotFoundError:
        print(f"error: file not found: {md_path}", file=sys.stderr)
        return 2

    if ANCHOR_END not in content:
        print(f"error: anchor `{ANCHOR_END}` not found in {md_path}", file=sys.stderr)
        return 1

    # 单行追加：在 anchor end 行之前插入 `- {feedback}\n`
    # feedback 内的换行替换成空格，保证 list item 单行
    sanitized = feedback.replace("\n", " ").replace("\r", " ").strip()
    new_line = f"- {sanitized}\n"
    new_content = content.replace(ANCHOR_END, new_line + ANCHOR_END, 1)

    try:
        md_path.write_text(new_content, encoding="utf-8")
    except OSError as e:
        print(f"error: write failed: {e}", file=sys.stderr)
        return 2

    return 0


def read(md_path: Path) -> int:
    try:
        content = md_path.read_text(encoding="utf-8")
    except FileNotFoundError:
        print(f"error: file not found: {md_path}", file=sys.stderr)
        return 2

    if ANCHOR_START not in content or ANCHOR_END not in content:
        print(f"error: anchor not found in {md_path}", file=sys.stderr)
        return 1

    # 提取两 anchor 之间的 list items
    start_line_end = content.index(ANCHOR_START)
    after_start = content.index("\n", start_line_end) + 1
    end_pos = content.index(ANCHOR_END)
    region = content[after_start:end_pos]

    # 只输出 `- ` 开头的行（list items），保持原序
    items = [line for line in region.split("\n") if line.startswith("- ")]
    print("\n".join(items))
    return 0


USAGE = """\
usage:
  feedback-pool.py append <md_path> <feedback_text>
  feedback-pool.py read <md_path>
"""


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(USAGE, file=sys.stderr)
        return 3

    cmd = argv[1]
    md_path = Path(argv[2]).expanduser()

    if cmd == "append":
        if len(argv) != 4:
            print(USAGE, file=sys.stderr)
            return 3
        return append(md_path, argv[3])

    if cmd == "read":
        if len(argv) != 3:
            print(USAGE, file=sys.stderr)
            return 3
        return read(md_path)

    print(f"error: unknown command `{cmd}`", file=sys.stderr)
    print(USAGE, file=sys.stderr)
    return 3


if __name__ == "__main__":
    sys.exit(main(sys.argv))
