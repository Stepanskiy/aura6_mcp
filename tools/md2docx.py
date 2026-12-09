# -*- coding: utf-8 -*-
"""Markdown (small subset) -> Word .docx converter built on python-docx.

Usage:
    python tools/md2docx.py <input.md | folder> <output folder> [--combine name.docx] [--lang uk|en]
"""
import argparse
import math
import re
import sys
from pathlib import Path

from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_COLOR_INDEX, WD_BREAK
from docx.opc.constants import RELATIONSHIP_TYPE as RT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Pt, Cm, RGBColor

BASE_FONT = "Calibri"
CODE_FONT = "Consolas"
HEAD_COLOR = RGBColor(0x1F, 0x38, 0x64)
MAX_IMG = Cm(16)
PAGE_TEXT_W_CM = 17.0
FOOTER_TEXT = {"uk": "Конфіденційно\tСторінка ", "en": "Confidential\tPage "}
LANG = "uk"

# ---------------------------------------------------------------- helpers

def set_fonts(rpr_owner_font, name):
    """Set ascii/hAnsi/eastAsia/cs font names, dropping theme overrides."""
    rpr = rpr_owner_font.element if hasattr(rpr_owner_font, "element") else rpr_owner_font
    rfonts = rpr.find(qn("w:rFonts"))
    if rfonts is None:
        rfonts = OxmlElement("w:rFonts")
        rpr.insert(0, rfonts)
    for a in ("asciiTheme", "hAnsiTheme", "eastAsiaTheme", "cstheme"):
        k = qn("w:" + a)
        if k in rfonts.attrib:
            del rfonts.attrib[k]
    for a in ("ascii", "hAnsi", "eastAsia", "cs"):
        rfonts.set(qn("w:" + a), name)


def run_set_font(run, name):
    set_fonts(run._r.get_or_add_rPr(), name)
    run.font.name = name
    set_fonts(run._r.get_or_add_rPr(), name)


def shade(el_pr, fill):
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), fill)
    el_pr.append(shd)


def par_border(p, side, color="999999", sz=6, space=4):
    ppr = p._p.get_or_add_pPr()
    bdr = ppr.find(qn("w:pBdr"))
    if bdr is None:
        bdr = OxmlElement("w:pBdr")
        ppr.append(bdr)
    b = OxmlElement("w:" + side)
    b.set(qn("w:val"), "single")
    b.set(qn("w:sz"), str(sz))
    b.set(qn("w:space"), str(space))
    b.set(qn("w:color"), color)
    bdr.append(b)


def add_field(run, instr):
    for t, txt in (("begin", None), (None, instr), ("separate", None), ("text", "1"), ("end", None)):
        if t in ("begin", "separate", "end"):
            fc = OxmlElement("w:fldChar")
            fc.set(qn("w:fldCharType"), t)
            run._r.append(fc)
        elif t is None:
            it = OxmlElement("w:instrText")
            it.set(qn("xml:space"), "preserve")
            it.text = " %s " % txt
            run._r.append(it)
        else:
            tt = OxmlElement("w:t")
            tt.text = txt
            run._r.append(tt)


def setup_document():
    doc = Document()
    sec = doc.sections[0]
    sec.page_width, sec.page_height = Cm(21.0), Cm(29.7)
    for m in ("left_margin", "right_margin", "top_margin", "bottom_margin"):
        setattr(sec, m, Cm(2))

    st = doc.styles
    normal = st["Normal"]
    normal.font.name = BASE_FONT
    normal.font.size = Pt(10.5)
    set_fonts(normal.element.get_or_add_rPr(), BASE_FONT)
    normal.paragraph_format.space_after = Pt(6)
    normal.paragraph_format.line_spacing = 1.08

    sizes = {"Heading 1": 16, "Heading 2": 13.5, "Heading 3": 11.5, "Heading 4": 10.5}
    for name, sz in sizes.items():
        s = st[name]
        s.font.name = BASE_FONT
        s.font.size = Pt(sz)
        s.font.bold = True
        s.font.italic = False
        s.font.color.rgb = HEAD_COLOR
        set_fonts(s.element.get_or_add_rPr(), BASE_FONT)
        s.paragraph_format.space_before = Pt(14 if name == "Heading 1" else 10)
        s.paragraph_format.space_after = Pt(6)
        s.paragraph_format.keep_with_next = True
    for name in ("List Bullet", "List Bullet 2"):
        st[name].paragraph_format.space_after = Pt(2)

    # footer
    fp = sec.footer.paragraphs[0]
    fp.text = ""
    pf = fp.paragraph_format
    pf.tab_stops.add_tab_stop(Cm(PAGE_TEXT_W_CM), alignment=2)  # right
    r = fp.add_run(FOOTER_TEXT[LANG])
    r.font.size = Pt(9)
    r.font.color.rgb = RGBColor(0x59, 0x59, 0x59)
    run_set_font(r, BASE_FONT)
    r2 = fp.add_run()
    r2.font.size = Pt(9)
    r2.font.color.rgb = RGBColor(0x59, 0x59, 0x59)
    run_set_font(r2, BASE_FONT)
    add_field(r2, "PAGE")
    return doc


# ---------------------------------------------------------------- inline

PLACEHOLDER = re.compile(r"\[(?:ЗАПОВНИТИ|TO FILL):[^\]]*\]")
INLINE_PATTERNS = [
    ("ph", PLACEHOLDER),
    ("code", re.compile(r"`([^`]+)`")),
    ("link", re.compile(r"\[([^\]]+)\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")),
    ("bold", re.compile(r"\*\*(?=\S)(.+?)(?<=\S)\*\*")),
    ("italic", re.compile(r"(?<![\*\w])\*(?=[^\s*])(.+?)(?<=[^\s*])\*(?![\*\w])")),
]
BR = re.compile(r"<br\s*/?>", re.I)


def _fmt(run, bold, italic, size, font, highlight=False, color=None, underline=False):
    if bold:
        run.bold = True
    if italic:
        run.italic = True
    if size:
        run.font.size = Pt(size)
    if font:
        run_set_font(run, font)
    if highlight:
        run.font.highlight_color = WD_COLOR_INDEX.YELLOW
    if color:
        run.font.color.rgb = color
    if underline:
        run.font.underline = True


def _plain(p, text, bold, italic, size, font, highlight=False):
    parts = BR.split(text)
    for i, part in enumerate(parts):
        if i:
            p.add_run().add_break()
        if part:
            r = p.add_run(part)
            _fmt(r, bold, italic, size, font, highlight)


def _hyperlink(p, text, url, bold, italic, size):
    rid = p.part.relate_to(url, RT.HYPERLINK, is_external=True)
    h = OxmlElement("w:hyperlink")
    h.set(qn("r:id"), rid)
    h.set(qn("w:history"), "1")
    r = p.add_run(text)
    _fmt(r, bold, italic, size, None, color=RGBColor(0x05, 0x63, 0xC1), underline=True)
    p._p.remove(r._r)
    h.append(r._r)
    p._p.append(h)


def add_inline(p, text, bold=False, italic=False, size=None, font=None, highlight=False):
    while text:
        best = None
        for kind, rx in INLINE_PATTERNS:
            m = rx.search(text)
            if m and (best is None or m.start() < best[1].start()):
                best = (kind, m)
        if best is None:
            _plain(p, text, bold, italic, size, font, highlight)
            return
        kind, m = best
        if m.start():
            _plain(p, text[:m.start()], bold, italic, size, font, highlight)
        if kind == "ph":
            _plain(p, m.group(0), bold, italic, size, font, True)
        elif kind == "code":
            r = p.add_run(m.group(1))
            _fmt(r, bold, italic, (size or 10.5) - 0.5, CODE_FONT, highlight)
        elif kind == "link":
            label, url = m.group(1), m.group(2)
            if url.lower().startswith("http"):
                _hyperlink(p, label, url, bold, italic, size)
            else:
                # links to sibling .md documents: show the document name without the extension
                if label.lower().endswith(".md"):
                    label = label[:-3]
                add_inline(p, label, bold, italic, size, font, highlight)
        elif kind == "bold":
            add_inline(p, m.group(1), True, italic, size, font, highlight)
        elif kind == "italic":
            add_inline(p, m.group(1), bold, True, size, font, highlight)
        text = text[m.end():]


# ---------------------------------------------------------------- block parsing

RE_FENCE = re.compile(r"^\s*(```|~~~)")
RE_HEAD = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
RE_HR = re.compile(r"^\s*([-*_])(\s*\1){2,}\s*$")
RE_BUL = re.compile(r"^(\s*)[-*+]\s+(.*)$")
RE_NUM = re.compile(r"^(\s*)(\d+)[.)]\s+(.*)$")
RE_IMG = re.compile(r"^\s*!\[([^\]]*)\]\(([^)]+)\)\s*$")
RE_QUOTE = re.compile(r"^\s*>\s?(.*)$")
RE_ALIGN = re.compile(r"^\s*\|?\s*:?-{1,}:?\s*(\|\s*:?-{1,}:?\s*)*\|?\s*$")


def split_row(line):
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|") and not s.endswith("\\|"):
        s = s[:-1]
    cells, cur, i = [], "", 0
    in_code = False
    while i < len(s):
        c = s[i]
        if c == "\\" and i + 1 < len(s) and s[i + 1] == "|":
            cur += "|"
            i += 2
            continue
        if c == "`":
            in_code = not in_code
        if c == "|" and not in_code:
            cells.append(cur.strip())
            cur = ""
        else:
            cur += c
        i += 1
    cells.append(cur.strip())
    return cells


def is_table_start(lines, i):
    return ("|" in lines[i] and i + 1 < len(lines) and "|" in lines[i + 1]
            and "-" in lines[i + 1] and RE_ALIGN.match(lines[i + 1]) is not None)


def is_block_start(lines, i):
    l = lines[i]
    return bool(RE_FENCE.match(l) or RE_HEAD.match(l) or RE_HR.match(l) or RE_BUL.match(l)
                or RE_NUM.match(l) or RE_IMG.match(l) or RE_QUOTE.match(l) or is_table_start(lines, i))


def render_table(doc, rows, aligns):
    ncols = max(len(r) for r in rows)
    rows = [r + [""] * (ncols - len(r)) for r in rows]
    table = doc.add_table(rows=len(rows), cols=ncols)
    try:
        table.style = "Table Grid"
    except Exception:
        pass
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.autofit = True
    # proportional widths from content length
    plain = lambda t: re.sub(r"[*`]", "", t)
    w = []
    for c in range(ncols):
        longest = max(len(plain(r[c])) for r in rows)
        w.append(min(max(math.sqrt(longest) * 3.0 + 2, 6), 60))
    tot = sum(w)
    widths = [Cm(PAGE_TEXT_W_CM * x / tot) for x in w]
    for ri, row in enumerate(rows):
        for ci, text in enumerate(row):
            cell = table.cell(ri, ci)
            cell.width = widths[ci]
            p = cell.paragraphs[0]
            p.paragraph_format.space_after = Pt(0)
            p.paragraph_format.space_before = Pt(0)
            p.paragraph_format.line_spacing = 1.0
            if ci < len(aligns) and aligns[ci]:
                p.alignment = aligns[ci]
            add_inline(p, text, bold=(ri == 0), size=9)
            if ri == 0:
                shade(cell._tc.get_or_add_tcPr(), "D9D9D9")
    # header row repeats, rows don't split
    trpr = table.rows[0]._tr.get_or_add_trPr()
    th = OxmlElement("w:tblHeader")
    trpr.append(th)
    for row in table.rows:
        cs = OxmlElement("w:cantSplit")
        row._tr.get_or_add_trPr().append(cs)
    # cell margins
    tblpr = table._tbl.tblPr
    mar = OxmlElement("w:tblCellMar")
    for side, v in (("top", 30), ("left", 80), ("bottom", 30), ("right", 80)):
        e = OxmlElement("w:" + side)
        e.set(qn("w:w"), str(v))
        e.set(qn("w:type"), "dxa")
        mar.append(e)
    tblpr.append(mar)
    sp = doc.add_paragraph()
    sp.paragraph_format.space_after = Pt(4)
    sp.paragraph_format.line_spacing = 0.6


def render_code(doc, code_lines):
    n = len(code_lines)
    for k, line in enumerate(code_lines):
        p = doc.add_paragraph()
        pf = p.paragraph_format
        pf.space_before = Pt(0)
        pf.space_after = Pt(6 if k == n - 1 else 0)
        pf.line_spacing = 1.0
        pf.left_indent = Cm(0.2)
        shade(p._p.get_or_add_pPr(), "F2F2F2")
        r = p.add_run(line.replace("\t", "    ") if line else " ")
        r.font.size = Pt(8.5)
        run_set_font(r, CODE_FONT)


def render_image(doc, alt, path_str, base_dir):
    path_str = path_str.strip().split(" ")[0]
    if path_str.startswith("http"):
        p = doc.add_paragraph()
        add_inline(p, "[" + (alt or path_str) + "]", italic=True)
        return
    path = (base_dir / path_str.replace("%20", " ")).resolve()
    if not path.exists():
        p = doc.add_paragraph()
        add_inline(p, "[зображення не знайдено: %s]" % path_str, italic=True)
        return
    doc.add_picture(str(path))
    shape = doc.inline_shapes[-1]
    if shape.width > MAX_IMG:
        ratio = MAX_IMG / shape.width
        shape.height = int(shape.height * ratio)
        shape.width = MAX_IMG
    doc.paragraphs[-1].alignment = WD_ALIGN_PARAGRAPH.CENTER
    if alt:
        c = doc.add_paragraph()
        c.alignment = WD_ALIGN_PARAGRAPH.CENTER
        add_inline(c, alt, italic=True, size=9)


def render_md(doc, md_path, state=None):
    md_path = Path(md_path)
    base = md_path.parent
    text = md_path.read_text(encoding="utf-8-sig").replace("\r\n", "\n").replace("\r", "\n")
    lines = text.split("\n")
    first_h1 = True
    i, n = 0, len(lines)
    while i < n:
        line = lines[i]
        if not line.strip():
            i += 1
            continue
        m = RE_FENCE.match(line)
        if m:
            fence = m.group(1)
            i += 1
            code = []
            while i < n and not lines[i].strip().startswith(fence):
                code.append(lines[i])
                i += 1
            i += 1
            render_code(doc, code)
            continue
        m = RE_HEAD.match(line)
        if m:
            level = min(len(m.group(1)), 4)
            p = doc.add_heading(level=level)
            add_inline(p, m.group(2))
            if level == 1 and first_h1:
                for r in p.runs:
                    r.font.size = Pt(20)
                first_h1 = False
            i += 1
            continue
        if RE_HR.match(line):
            p = doc.add_paragraph()
            p.paragraph_format.space_after = Pt(6)
            p.paragraph_format.line_spacing = 0.5
            par_border(p, "bottom", "BFBFBF", 4, 1)
            i += 1
            continue
        if is_table_start(lines, i):
            header = split_row(lines[i])
            aligns = []
            for c in split_row(lines[i + 1]):
                c = c.strip()
                if c.startswith(":") and c.endswith(":"):
                    aligns.append(WD_ALIGN_PARAGRAPH.CENTER)
                elif c.endswith(":"):
                    aligns.append(WD_ALIGN_PARAGRAPH.RIGHT)
                else:
                    aligns.append(None)
            rows = [header]
            i += 2
            while i < n and lines[i].strip() and "|" in lines[i]:
                rows.append(split_row(lines[i]))
                i += 1
            render_table(doc, rows, aligns)
            continue
        m = RE_IMG.match(line)
        if m:
            render_image(doc, m.group(1), m.group(2), base)
            i += 1
            continue
        if RE_QUOTE.match(line):
            buf = []
            while i < n and RE_QUOTE.match(lines[i]):
                buf.append(RE_QUOTE.match(lines[i]).group(1).strip())
                i += 1
            paras, cur = [], []
            for b in buf:
                if b:
                    cur.append(b)
                elif cur:
                    paras.append(" ".join(cur))
                    cur = []
            if cur:
                paras.append(" ".join(cur))
            for t in paras:
                p = doc.add_paragraph()
                p.paragraph_format.left_indent = Cm(0.8)
                par_border(p, "left", "8EA9DB", 18, 8)
                add_inline(p, t, italic=True)
            continue
        mb, mn = RE_BUL.match(line), RE_NUM.match(line)
        if mb or mn:
            m = mb or mn
            indent = len(m.group(1).replace("\t", "    "))
            body = m.group(2) if mb else m.group(3)
            i += 1
            while (i < n and lines[i].strip() and lines[i][0] in " \t"
                   and not RE_BUL.match(lines[i]) and not RE_NUM.match(lines[i])):
                body += " " + lines[i].strip()
                i += 1
            level = 2 if indent >= 2 else 1
            if mb:
                p = doc.add_paragraph(style="List Bullet 2" if level == 2 else "List Bullet")
            else:
                p = doc.add_paragraph()
                pf = p.paragraph_format
                pf.left_indent = Cm(0.63 + 0.63 * (level - 1))
                pf.first_line_indent = Cm(-0.63)
                pf.space_after = Pt(2)
                pf.tab_stops.add_tab_stop(Cm(0.63 + 0.63 * (level - 1)))
                body = "%s.\t%s" % (m.group(2), body)
            add_inline(p, body)
            continue
        # paragraph
        buf = [line.strip()]
        i += 1
        while i < n and lines[i].strip() and not is_block_start(lines, i):
            buf.append(lines[i].strip())
            i += 1
        p = doc.add_paragraph()
        add_inline(p, " ".join(buf))


def page_break(doc):
    doc.add_paragraph().add_run().add_break(WD_BREAK.PAGE)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Convert Markdown to Word .docx")
    ap.add_argument("input", help="a .md file or a folder with .md files")
    ap.add_argument("output", help="output folder")
    ap.add_argument("--combine", metavar="NAME.docx", help="also build one combined document")
    ap.add_argument("--lang", choices=sorted(FOOTER_TEXT), default="uk", help="footer language (default: uk)")
    a = ap.parse_args(argv)
    global LANG
    LANG = a.lang
    src, out = Path(a.input), Path(a.output)
    out.mkdir(parents=True, exist_ok=True)
    files = [src] if src.is_file() else sorted(src.glob("*.md"), key=lambda p: p.name.lower())
    if not files:
        print("No .md files found", file=sys.stderr)
        return 1
    for f in files:
        doc = setup_document()
        render_md(doc, f)
        dst = out / (f.stem + ".docx")
        doc.save(str(dst))
        print("OK  %s -> %s" % (f.name, dst))
    if a.combine:
        doc = setup_document()
        for k, f in enumerate(files):
            if k:
                page_break(doc)
            render_md(doc, f)
        name = a.combine if a.combine.lower().endswith(".docx") else a.combine + ".docx"
        dst = out / name
        doc.save(str(dst))
        print("OK  combined (%d files) -> %s" % (len(files), dst))
    return 0


if __name__ == "__main__":
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    sys.exit(main())
