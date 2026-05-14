#!/usr/bin/env python3
"""
feishu_fetch.py: 飞书文档 → Obsidian Markdown 一键保存

用法:
  python3 feishu_fetch.py <feishu_url> [dest_path]

转换规则（确定性，可幂等）:
  <text color="X">               → <span style="color:..."> 保留原色
  <text bgcolor="Y">             → <span style="background:..."> 保留背景色
  <text color+bgcolor>           → <span style="color:...;background:...">
  <text 无样式属性>              → 剥标签保留内容
  <file token name>              → 📎 **文件名**（飞书文件: token）
  <image token>                  → ![[filename]] + 自动下载到 原始素材/image/
  <grid> 纯图片                  → pipe table 并排展示 + ![[img|width]]
  <grid> 含文字                  → 顺序平铺
  <lark-table>                   → HTML table（支持 colspan）
  <callout>                      → > [!tip] Obsidian callout
  <mention-doc>                  → [标题]（飞书: token）
  <!-- Unsupported block -->     → 占位提示
  {align="..."}                  → 移除
"""

import sys
import json
import re
import subprocess
from datetime import date
from pathlib import Path
from html.parser import HTMLParser


# ── 常量 ──────────────────────────────────────────────────────────────────────

_EXT_MAP = {
    "image/png": ".png",
    "image/jpeg": ".jpg",
    "image/gif": ".gif",
    "image/webp": ".webp",
}

_IMAGE_DIR = "原始素材/image"


# ── 图片下载 ──────────────────────────────────────────────────────────────────

def download_images(raw_md: str, media_rel: str) -> str:
    """下载 <image token="..."> 到 media_rel（相对于 cwd），替换为 ![[filename]]"""
    media_dir = Path(media_rel)
    media_dir.mkdir(parents=True, exist_ok=True)
    pattern = re.compile(
        r'<image\s+token="([^"]+)"'
        r'(?:\s+width="(\d+)")?'
        r'(?:\s+height="(\d+)")?'
        r'[^/]*/>', re.IGNORECASE)
    tokens_found = [(m.group(1), m.group(2)) for m in pattern.finditer(raw_md)]
    if not tokens_found:
        return raw_md

    unique_tokens = list(dict.fromkeys(t[0] for t in tokens_found))
    print(f"发现 {len(unique_tokens)} 张图片，开始下载...")
    token_to_file: dict[str, str | None] = {}

    for token in unique_tokens:
        rel_out = f"{media_rel}/{token}"
        result = subprocess.run(
            ["lark-cli", "docs", "+media-download",
             "--token", token, "--output", rel_out, "--overwrite"],
            capture_output=True, text=True)
        if result.returncode != 0:
            print(f"  ⚠️  下载失败 {token[:12]}…: {result.stderr.strip()}", file=sys.stderr)
            token_to_file[token] = None
            continue
        try:
            data = json.loads(result.stdout)["data"]
            saved = Path(data["saved_path"])
            token_to_file[token] = saved.name
            print(f"  ✅ {token[:12]}… → {saved.name}")
        except Exception as e:
            print(f"  ⚠️  处理失败 {token[:12]}…: {e}", file=sys.stderr)
            token_to_file[token] = None

    def replace_img(m):
        token = m.group(1)
        fname = token_to_file.get(token)
        if not fname:
            return f"*[图片加载失败: {token[:12]}…]*"
        return f"![[{fname}]]"

    return pattern.sub(replace_img, raw_md)


# ── Grid 处理 ─────────────────────────────────────────────────────────────────

def _replace_grid(m):
    """<grid cols="N"> → pipe table（纯图片）或顺序平铺（含文字）"""
    grid_html = m.group(0)
    cols_match = re.search(r'cols="(\d+)"', grid_html)
    num_cols = int(cols_match.group(1)) if cols_match else 2

    columns = re.findall(r'<column[^>]*>([\s\S]*?)</column>', grid_html, re.IGNORECASE)
    if not columns:
        return ''

    img_pat = re.compile(r'!\[\[([^\]|]+?)(?:\|[^\]]*?)?\]\]')

    col_images = []
    col_has_text = False
    for col in columns:
        imgs = img_pat.findall(col)
        remaining = img_pat.sub('', col)
        remaining = re.sub(r'<[^>]+>', '', remaining)
        remaining = remaining.strip()
        if len(remaining) > 20:
            col_has_text = True
        col_images.append(imgs)

    if not col_has_text and any(col_images):
        img_width = max(200, 600 // num_cols)
        all_imgs = []
        for imgs in col_images:
            for img in imgs:
                all_imgs.append(f'![[{img}|{img_width}]]')
            if not imgs:
                all_imgs.append(' ')

        rows = []
        for i in range(0, len(all_imgs), num_cols):
            row = all_imgs[i:i + num_cols]
            while len(row) < num_cols:
                row.append(' ')
            rows.append('| ' + ' | '.join(row) + ' |')

        header = '| ' + ' | '.join([' '] * num_cols) + ' |'
        sep = '|' + '|'.join(['---'] * num_cols) + '|'
        return '\n\n' + header + '\n' + sep + '\n' + '\n'.join(rows) + '\n\n'
    else:
        parts = []
        for col in columns:
            content = col.strip()
            if content:
                parts.append(content)
        return '\n\n' + '\n\n'.join(parts) + '\n\n'


# ── 表格处理 ──────────────────────────────────────────────────────────────────

_FEISHU_COLORS = {
    "red": "#d83931", "blue": "#245bdb", "green": "#1a7f37",
    "purple": "#6425d0", "orange": "#d4700a", "gray": "#646a73",
    "yellow": "#c09400", "pink": "#d63384",
}
_FEISHU_BGCOLORS = {
    "light-yellow": "#fef9c3", "light-blue": "#dbeafe", "light-green": "#dcfce7",
    "light-purple": "#f3e8ff", "light-red": "#fee2e2", "light-gray": "#f3f4f6",
}


class _TableParser(HTMLParser):
    TABLE  = {"lark-table", "table"}
    ROW    = {"lark-tr", "tr"}
    HEADER = {"lark-th", "th"}
    CELL   = {"lark-td", "td"}

    def __init__(self):
        super().__init__()
        self.rows: list[tuple[bool, list[tuple[str, int]]]] = []
        self.cur_row: list[tuple[str, int]] = []
        self.cur_cell = ""
        self.is_hdr = self.in_cell = False
        self._cur_colspan = 1
        self._text_stack: list[dict] = []
        self._max_cols = 0

    def handle_starttag(self, tag, attrs):
        t = tag.lower()
        if t in self.ROW:
            self.cur_row, self.is_hdr = [], False
        elif t in self.HEADER:
            self.in_cell = self.is_hdr = True
            self.cur_cell = ""
            d = dict(attrs)
            self._cur_colspan = int(d.get("colspan", "1"))
        elif t in self.CELL:
            self.in_cell = True
            self.cur_cell = ""
            d = dict(attrs)
            self._cur_colspan = int(d.get("colspan", "1"))
        elif t == "text" and self.in_cell:
            d = dict(attrs)
            self._text_stack.append(d)
            color = d.get("color")
            bgcolor = d.get("bgcolor", "")
            if color and bgcolor:
                self.cur_cell += f"\x01CBG:{color}:{bgcolor}\x01"
            elif bgcolor:
                self.cur_cell += f"\x01BG:{bgcolor}\x01"
            elif color:
                self.cur_cell += f"\x01C:{color}\x01"

    def handle_endtag(self, tag):
        t = tag.lower()
        if t == "text" and self._text_stack:
            d = self._text_stack.pop()
            color = d.get("color")
            bgcolor = d.get("bgcolor", "")
            if color and bgcolor:
                self.cur_cell += "\x01/CBG\x01"
            elif bgcolor:
                self.cur_cell += "\x01/BG\x01"
            elif color:
                self.cur_cell += "\x01/C\x01"
        elif t in self.ROW:
            if self.cur_row:
                logical_width = sum(cs for _, cs in self.cur_row)
                self._max_cols = max(self._max_cols, logical_width)
                self.rows.append((self.is_hdr, self.cur_row[:]))
        elif t in (self.HEADER | self.CELL):
            self.cur_row.append((self.cur_cell.strip(), self._cur_colspan))
            self._cur_colspan = 1
            self.in_cell = False

    def handle_data(self, data):
        if self.in_cell:
            self.cur_cell += data

    @staticmethod
    def _apply_cell_markers(text: str) -> str:
        """将占位标记转为 HTML inline style，保留飞书原有的视觉层级"""

        def _css_color(name: str) -> str:
            return _FEISHU_COLORS.get(name, name)

        def _css_bgcolor(name: str) -> str:
            return _FEISHU_BGCOLORS.get(name, name)

        def _replace_cbg(m):
            color, bgcolor, content = m.group(1), m.group(2), m.group(3)
            css = f'color:{_css_color(color)};background:{_css_bgcolor(bgcolor)};padding:0 2px'
            return f'<span style="{css}">{content}</span>'

        def _replace_bg(m):
            bgcolor, content = m.group(1), m.group(2)
            if "yellow" in bgcolor:
                return f'<mark>{content}</mark>'
            return f'<span style="background:{_css_bgcolor(bgcolor)};padding:0 2px">{content}</span>'

        def _replace_c(m):
            color, content = m.group(1), m.group(2)
            return f'<span style="color:{_css_color(color)}">{content}</span>'

        text = re.sub(r'\x01CBG:([^:]+):([^\x01]+)\x01(.*?)\x01/CBG\x01',
                      _replace_cbg, text, flags=re.DOTALL)
        text = re.sub(r'\x01BG:([^\x01]+)\x01(.*?)\x01/BG\x01',
                      _replace_bg, text, flags=re.DOTALL)
        text = re.sub(r'\x01C:([^\x01]+)\x01(.*?)\x01/C\x01',
                      _replace_c, text, flags=re.DOTALL)
        text = re.sub(r'\x01[A-Z/C:a-z-]+\x01', '', text)
        return text

    @staticmethod
    def _md_inline_to_html(text: str) -> str:
        """Markdown 行内格式 → HTML（Obsidian 不在 HTML 块内解析 MD）"""
        text = re.sub(r'\*\*(.+?)\*\*', r'<strong>\1</strong>', text)
        text = re.sub(r'\*([^*\n<]+?)\*', r'<em>\1</em>', text)
        text = re.sub(r'~~(.+?)~~', r'<del>\1</del>', text)
        text = re.sub(r'`([^`\n]+?)`', r'<code>\1</code>', text)
        return text

    @staticmethod
    def _clean_cell(text: str) -> str:
        """逐行处理 cell 内容"""
        text = text.strip()
        text = re.sub(r'\{[a-z-]+="[^"]*"\}', '', text)
        text = re.sub(r'</?grid[^>]*>', '', text, flags=re.IGNORECASE)
        text = re.sub(r'</?column[^>]*>', '', text, flags=re.IGNORECASE)
        text = re.sub(r'<!--.*?-->', '', text, flags=re.DOTALL)
        text = re.sub(r'<mention-doc\s+token="[^"]*"[^>]*>([^<]*)</mention-doc>',
                       r'\1', text, flags=re.IGNORECASE)

        img_pat = re.compile(r'!\[\[([^\]|]+?)(?:\|(\d+))?\]\]')
        url_pat = re.compile(r'(https?://\S+)')

        parts = []
        for line in text.split('\n'):
            line = line.strip()
            if not line:
                continue
            heading = re.match(r'^(#{1,6})\s+(.+)$', line)
            if heading:
                htext = re.sub(r'^\*{1,2}(.+)\*{1,2}$', r'\1', heading.group(2).strip())
                htext = _TableParser._md_inline_to_html(htext)
                parts.append(f'<strong>{htext}</strong>')
            elif re.match(r'^[-*=]{3,}\s*$', line):
                parts.append('<span style="display:block;border-top:1px solid currentColor;'
                             'opacity:0.2;margin:3px 0"></span>')
            else:
                processed = img_pat.sub(
                    lambda im: (f'<img src="{_IMAGE_DIR}/{im.group(1)}" '
                                f'width="{im.group(2) or 200}" '
                                f'style="max-width:100%;border-radius:4px">'),
                    line)
                processed = url_pat.sub(r'<a href="\1">\1</a>', processed)
                processed = _TableParser._apply_cell_markers(processed)
                parts.append(_TableParser._md_inline_to_html(processed))

        return '<br>'.join(parts)

    def to_md(self) -> str:
        """输出 HTML table，支持 colspan"""
        if not self.rows:
            return ""

        cols = self._max_cols or max(
            sum(cs for _, cs in row) for _, row in self.rows
        )
        if cols == 0:
            return ""
        clean = self._clean_cell

        out = ['<table style="width:100%">']
        first_row = True
        for is_hdr_row, cells in self.rows:
            tag = "th" if (is_hdr_row or first_row) else "td"
            style_base = ("text-align:left;padding:4px 8px;font-weight:normal"
                          if tag == "th" else "vertical-align:top;padding:4px 8px")

            if first_row and tag == "th":
                out.append('<thead>')
            elif first_row:
                out.append('<thead>')
                tag = "th"
                style_base = "text-align:left;padding:4px 8px;font-weight:normal"

            out.append('<tr>')
            for cell_text, colspan in cells:
                cs_attr = f' colspan="{colspan}"' if colspan > 1 else ''
                out.append(f'<{tag} style="{style_base}"{cs_attr}>{clean(cell_text)}</{tag}>')
            out.append('</tr>')

            if first_row:
                out.append('</thead><tbody>')
                first_row = False

        out.append('</tbody></table>')
        return '\n'.join(out)


def _replace_table(m):
    p = _TableParser()
    p.feed(m.group(0))
    md = p.to_md()
    return "\n\n" + md + "\n\n" if md else "\n\n*[表格内容无法转换，请访问原文档]*\n\n"


# ── Callout 处理 ──────────────────────────────────────────────────────────────

_CALLOUT_MAP = {
    "star2": "tip",
    "warning": "warning",
    "bulb": "tip",
    "memo": "note",
    "pushpin": "info",
}


def _replace_callout(m):
    attrs_str = m.group(1)
    content = m.group(2).strip()
    emoji_match = re.search(r'emoji="([^"]*)"', attrs_str)
    emoji = emoji_match.group(1) if emoji_match else ""
    callout_type = _CALLOUT_MAP.get(emoji, "tip")
    lines = content.splitlines()
    result = f"\n> [!{callout_type}]\n"
    for line in lines:
        result += f"> {line}\n"
    return result + "\n"


# ── 主转换函数 ────────────────────────────────────────────────────────────────

def convert(raw: str) -> str:
    """确定性格式转换：飞书 Markdown → Obsidian Markdown

    规则按固定顺序执行，无 AI 判断，可幂等。
    """

    # 1. 不支持的块类型 → 占位提示（保留而非删除）
    raw = re.sub(r'<!--\s*Unsupported block type:\s*(\d+)\s*-->',
                 r'*[不支持的内容块(type:\1)，请查看原文档]*', raw)
    raw = re.sub(r'<!--.*?-->', '', raw, flags=re.DOTALL)

    # 2. 处理表格（表格内的 text/grid/colspan 由 _TableParser 处理）
    raw = re.sub(
        r'<(?:lark-table|table)[\s\S]*?</(?:lark-table|table)>',
        _replace_table, raw, flags=re.IGNORECASE)

    # 3. 处理剩余独立 grid（表格内的已在步骤 2 消费）
    raw = re.sub(
        r'<grid\s[^>]*>[\s\S]*?</grid>',
        _replace_grid, raw, flags=re.IGNORECASE)

    # 4. Callout → Obsidian callout
    raw = re.sub(
        r'<callout([^>]*)>([\s\S]*?)</callout>',
        _replace_callout, raw, flags=re.IGNORECASE)

    # 5. mention-doc → 纯文本标注
    raw = re.sub(
        r'<mention-doc\s+token="([^"]*)"[^>]*>([^<]*)</mention-doc>',
        r'[\2]（飞书: \1）', raw, flags=re.IGNORECASE)

    # 6. 文字格式转换 — 统一用 <span> 保留颜色/背景色
    def _convert_text_tag(m):
        full = m.group(0)
        content = m.group(1)
        color_m = re.search(r'color="([^"]*)"', full)
        bgcolor_m = re.search(r'bgcolor="([^"]*)"', full)
        color = color_m.group(1) if color_m else None
        bgcolor = bgcolor_m.group(1) if bgcolor_m else None
        if not color and not bgcolor:
            return content
        styles = []
        if color:
            styles.append(f"color:{_FEISHU_COLORS.get(color, color)}")
        if bgcolor:
            styles.append(f"background:{_FEISHU_BGCOLORS.get(bgcolor, bgcolor)}")
            styles.append("padding:0 2px")
        return f'<span style="{";".join(styles)}">{content}</span>'

    raw = re.sub(r'<text\s[^>]*>([\s\S]*?)</text>', _convert_text_tag, raw, flags=re.IGNORECASE)
    raw = re.sub(r'<text[^>]*>([\s\S]*?)</text>', r'\1', raw, flags=re.IGNORECASE)

    # 7. 文件附件 → 可读占位（保留文件名和 token，便于后续下载）
    raw = re.sub(
        r'<file\s+token="([^"]*)"[^>]*name="([^"]*)"[^/]*/?>',
        r'📎 **\2**（飞书文件: \1）', raw, flags=re.IGNORECASE)

    # 8. sheet 占位
    raw = re.sub(r'<sheet[^/]*/?>',
                 "*[飞书嵌入表格，请访问原文档查看]*", raw, flags=re.IGNORECASE)

    # 9. 移除对齐属性
    raw = re.sub(r'\s*\{[a-z-]+="[^"]*"\}', '', raw)

    # 10. 移除残留 HTML 标签（grid/column/lark-*/block-ref 等，保留内容）
    raw = re.sub(r'</?(?:lark-[a-z-]+|grid|column|block-ref)[^>]*>', '', raw, flags=re.IGNORECASE)

    # 11. 清理格式伪影
    raw = re.sub(r'\*\*\s*\*\*', '', raw)           # 空的 ** **
    raw = re.sub(r'==\s*==', '', raw)               # 空的 == ==
    raw = re.sub(r'\*\*([^*\n]{0,2})\*\*', r'\1', raw)  # 过短的加粗（如纯空格）

    # 12. 清理多余空行
    raw = re.sub(r'\n{3,}', '\n\n', raw)

    return raw.strip()


# ── 主流程 ────────────────────────────────────────────────────────────────────

def sanitize(name: str) -> str:
    return re.sub(r'[/\\:*?"<>|]', '', name).strip()


def resolve_dest(dest_arg: str | None, title: str) -> str:
    fname = sanitize(title) + ".md"
    if not dest_arg:
        return fname
    p = Path(dest_arg)
    if p.is_dir() or dest_arg.endswith("/"):
        return str(p / fname)
    if p.suffix != ".md":
        return str(p.with_suffix(".md"))
    return dest_arg


_TYPE_MAP = {
    "IP档案": "IP档案",
    "脚本": "脚本",
    "对标收集": "对标收集",
}


def _build_frontmatter(title: str, source: str, today: str, dest: str) -> str:
    """从目标路径自动推断 type 和 项目，生成 frontmatter"""
    fields = [
        f'title: "{title}"',
    ]

    proj_m = re.search(r'项目_([^/]+)', dest)
    if proj_m:
        fields.append(f'项目: {proj_m.group(1)}')

    for dir_name, type_val in _TYPE_MAP.items():
        if f'/{dir_name}/' in f'/{dest}':
            fields.append(f'type: {type_val}')
            break

    fields.extend([
        f'source: "{source}"',
        f'fetched: "{today}"',
        'tags: []',
    ])
    return '---\n' + '\n'.join(fields) + '\n---'


def fetch(url: str):
    result = subprocess.run(
        ["lark-cli", "docs", "+fetch", "--doc", url],
        capture_output=True, text=True)
    if result.returncode != 0:
        print(f"lark-cli 错误: {result.stderr}", file=sys.stderr)
        sys.exit(1)
    data = json.loads(result.stdout)
    if not data.get("ok"):
        print(f"抓取失败: {data}", file=sys.stderr)
        sys.exit(1)
    d = data["data"]
    md = d["markdown"]
    while d.get("has_more"):
        r2 = subprocess.run(
            ["lark-cli", "docs", "+fetch", "--doc", url,
             "--offset", str(d.get("length", 0))],
            capture_output=True, text=True)
        d = json.loads(r2.stdout)["data"]
        md += d["markdown"]
    return data["data"]["title"], md


def main():
    if len(sys.argv) < 2:
        print("用法: python3 feishu_fetch.py <url_or_token> [dest_path]", file=sys.stderr)
        sys.exit(1)

    url      = sys.argv[1]
    dest_arg = sys.argv[2] if len(sys.argv) > 2 else None

    print(f"正在抓取...")
    title, raw_md = fetch(url)

    raw_md = download_images(raw_md, _IMAGE_DIR)

    print(f"正在转换格式...")
    clean_md = convert(raw_md)

    dest = resolve_dest(dest_arg, title)
    today = date.today().isoformat()
    frontmatter = _build_frontmatter(title, url, today, dest)
    full_content = frontmatter + "\n\n" + clean_md + "\n"

    out = Path.cwd() / dest
    out.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["obsidian", "create", f"path={dest}",
         f"content={frontmatter}", "overwrite", "silent"],
        capture_output=True)

    out.write_text(full_content, encoding="utf-8")
    print(f"✅ 已保存到 {dest}（{len(clean_md)} 字符）")


if __name__ == "__main__":
    main()
