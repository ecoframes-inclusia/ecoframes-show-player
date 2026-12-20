# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""
Make app-player/docs/operator-guide.pdf from app-player/docs/operator-guide.md (P7, the operator's
quick-start guide in Greek and English, the design notes of the player "Festival build"), A4 portrait, with the
screenshots the guide names (the app's golden test images, test/goldens/*.png).

It reads the small part of Markdown the guide uses: # ## ### headings, paragraphs, - and 1. lists
(with indented continuation lines and pictures inside them), | tables |, ![caption](picture),
**bold**, `code` and [text](link). It stops with an error when a picture is missing, so a renamed
golden is noticed.

    python app-player\\tools\\make_operator_guide.py
    python app-player\\tools\\make_operator_guide.py --out C:\\temp\\guide.pdf

Fonts: Noto Sans Medium (the app's own; app-player/assets/fonts, else C:\\tools\\fonts),
Segoe UI Bold for bold when Windows has it, Consolas for code.
"""
import argparse
import os
import re
import sys

from reportlab import rl_config
from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (Image, KeepTogether, ListFlowable, ListItem, PageBreak, Paragraph,
                                SimpleDocTemplate, Spacer, Table, TableStyle)

APP = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SRC = os.path.join(APP, "docs", "operator-guide.md")
OUT = os.path.join(APP, "docs", "operator-guide.pdf")

# 0.52.0: the pictures as plain deflated bytes: reportlab's default ASCII85 text form adds a quarter to each.
rl_config.useA85 = 0


def _font(paths):
    for p in paths:
        if os.path.exists(p):
            return p
    return None


def register_fonts():
    body = _font([os.path.join(APP, "assets", "fonts", "NotoSans-Medium.ttf"),
                  r"C:\tools\fonts\NotoSans-Medium.ttf"])
    if body is None:
        sys.exit("Noto Sans Medium not found (app-player/assets/fonts or C:\\tools\\fonts)")
    pdfmetrics.registerFont(TTFont("Body", body))
    bold = _font([r"C:\Windows\Fonts\segoeuib.ttf"])
    pdfmetrics.registerFont(TTFont("BodyB", bold or body))
    mono = _font([r"C:\Windows\Fonts\consola.ttf"])
    pdfmetrics.registerFont(TTFont("Mono", mono or body))
    pdfmetrics.registerFontFamily("Body", normal="Body", bold="BodyB", italic="Body", boldItalic="BodyB")


INK = colors.HexColor("#16191D")
MUTED = colors.HexColor("#5F6670")
ACCENT = colors.HexColor("#1F4E8C")
RULE = colors.HexColor("#C9CED6")
HEAD_BG = colors.HexColor("#E9EDF3")

ST = {
    "h1": ParagraphStyle("h1", fontName="BodyB", fontSize=19, leading=24, textColor=INK, spaceAfter=6),
    "h2": ParagraphStyle("h2", fontName="BodyB", fontSize=15, leading=19, textColor=ACCENT, spaceBefore=4, spaceAfter=6, keepWithNext=1),
    "h3": ParagraphStyle("h3", fontName="BodyB", fontSize=11.5, leading=15, textColor=ACCENT, spaceBefore=10, spaceAfter=4, keepWithNext=1),
    "p": ParagraphStyle("p", fontName="Body", fontSize=9.4, leading=13, textColor=INK, spaceAfter=5, alignment=TA_LEFT),
    "li": ParagraphStyle("li", fontName="Body", fontSize=9.4, leading=13, textColor=INK, spaceAfter=2),
    "cell": ParagraphStyle("cell", fontName="Body", fontSize=8.6, leading=11.4, textColor=INK),
    "cap": ParagraphStyle("cap", fontName="Body", fontSize=8, leading=10, textColor=MUTED, spaceBefore=2, spaceAfter=8),
}


def inline(text):
    """Markdown inline -> reportlab's mini HTML."""
    text = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)  # links: their words
    text = re.sub(r"`([^`]+)`", r'<font name="Mono">\1</font>', text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"(?<![\w*])\*([^*]+)\*(?![\w*])", r"<i>\1</i>", text)
    return text


IMG_RE = re.compile(r"^!\[([^\]]*)\]\(([^)]+)\)$")


# 0.35.0: 40 (was 64): the guide grew to 9.7 MB at 0.34.0, close to the hooks' 10 MB per file; 40 colours keep
# the screenshots readable and the PDF near 8.7 MB. 0.44.0: 32 (10.5 MB with 40 colours and section 40). 0.48.0: 24 (10.6 MiB with 32 colours and
# sections 44-46; 9.7 MiB with 24, the text still sharp, the hues a little off). (Scaling the pictures down made it larger: the resampled
# edges compress worse.) 0.52.0, measured with sections 47-50 in: 24 colours, no ASCII85 (above): 9.08 MiB; 1280 px wide: 12.51
# MiB, worse again; a second deflate pass: 9.07 MiB; 16 colours: 8.19 MiB, but the meters lose their green. Stay at 24.
COLOURS = 24


def compact(path):
    """The picture as the PDF keeps it: the screenshot in COLOURS colours (median cut, no dithering), the
    same pixels on the page; the PDF shrinks from 9.6 to about 7.8 MB, so the guide stays under the
    repository's 10 MB per file (0.26.0). The golden itself is unchanged. Without Pillow: the file."""
    try:
        import io
        from PIL import Image as PilImage
    except ImportError:
        return path
    with PilImage.open(path) as im:
        q = im.convert("RGB").quantize(colors=COLOURS, method=PilImage.Quantize.MEDIANCUT, dither=PilImage.Dither.NONE)
        buf = io.BytesIO()
        q.save(buf, "PNG", optimize=True)
    buf.seek(0)
    return buf


def picture(caption, rel, width, base, keep=True):
    path = os.path.normpath(os.path.join(base, rel))
    if not os.path.exists(path):
        raise FileNotFoundError(f"picture not found: {rel} ({path})")
    from reportlab.lib.utils import ImageReader
    iw, ih = ImageReader(path).getSize()
    w = min(width, iw)
    h = ih * w / iw
    img = Image(compact(path), width=w, height=h)
    img.hAlign = "LEFT"
    flows = [img, Paragraph(inline(caption), ST["cap"])]
    # (inside a list item a KeepTogether cannot move to the next page: the item keeps them)
    return KeepTogether(flows) if keep else flows


def table(rows, width):
    cells = [[c.strip() for c in r.strip().strip("|").split("|")] for r in rows]
    cells = [r for r in cells if not all(re.fullmatch(r":?-{2,}:?", c) for c in r)]
    data = [[Paragraph(inline(c), ST["cell"]) for c in r] for r in cells]
    cols = len(cells[0])
    widths = [width * 0.28] + [width * 0.72 / (cols - 1)] * (cols - 1) if cols > 1 else [width]
    t = Table(data, colWidths=widths, repeatRows=1)
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), HEAD_BG),
        ("LINEBELOW", (0, 0), (-1, -1), 0.4, RULE),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("TOPPADDING", (0, 0), (-1, -1), 3),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
    ]))
    return t


def parse(md, width, base):
    """The guide's Markdown as flowables; the English part starts on a new page."""
    lines = md.splitlines()
    out, para, i = [], [], 0
    pictures = []
    parts_seen = 0

    def flush():
        if para:
            out.append(Paragraph(inline(" ".join(para)), ST["p"]))
            para.clear()

    while i < len(lines):
        line = lines[i].rstrip()
        s = line.strip()
        if not s:
            flush()
            i += 1
            continue
        m = re.match(r"^(#{1,3}) (.*)$", s)
        if m:
            flush()
            level, title = len(m.group(1)), m.group(2)
            if level == 2:
                parts_seen += 1
                if parts_seen > 1:
                    out.append(PageBreak())
            out.append(Paragraph(inline(title), ST[f"h{level}"]))
            i += 1
            continue
        im = IMG_RE.match(s)
        if im:
            flush()
            out.append(picture(im.group(1), im.group(2), width, base))
            pictures.append(im.group(2))
            i += 1
            continue
        if s.startswith("|"):
            flush()
            rows = []
            while i < len(lines) and lines[i].strip().startswith("|"):
                rows.append(lines[i])
                i += 1
            out.append(table(rows, width))
            out.append(Spacer(1, 6))
            continue
        lm = re.match(r"^(- |\d+\. )(.*)$", s)
        if lm and not line.startswith(" "):
            flush()
            numbered = lm.group(1)[0].isdigit()
            items = []
            while i < len(lines):
                cur = lines[i].rstrip()
                cm = re.match(r"^(- |\d+\. )(.*)$", cur)
                if cm:
                    items.append([cm.group(2)])
                    i += 1
                    continue
                if cur.startswith("  ") and items:
                    items[-1].append(cur.strip())
                    i += 1
                    continue
                if not cur.strip() and i + 1 < len(lines) and lines[i + 1].startswith("  ") and items:
                    items[-1].append("")
                    i += 1
                    continue
                break
            flows = []
            for it in items:
                parts, words = [], []
                for piece in it + [""]:
                    pm = IMG_RE.match(piece)
                    if pm or not piece:
                        if words:
                            parts.append(Paragraph(inline(" ".join(words)), ST["li"]))
                            words = []
                        if pm:
                            parts.extend(picture(pm.group(1), pm.group(2), width - 18, base, keep=False))
                            pictures.append(pm.group(2))
                    else:
                        words.append(piece)
                flows.append(ListItem(parts, leftIndent=14))
            out.append(ListFlowable(flows, bulletType="1" if numbered else "bullet", start="1" if numbered else None,
                                    bulletFontName="Body", bulletFontSize=9, leftIndent=14, bulletColor=ACCENT))
            out.append(Spacer(1, 4))
            continue
        para.append(s)
        i += 1
    flush()
    return out, pictures


def footer(canvas, doc):
    canvas.saveState()
    canvas.setFont("Body", 7.5)
    canvas.setFillColor(MUTED)
    canvas.drawString(doc.leftMargin, 12 * mm, "EcoFrames Show Player: οδηγός χειριστή / operator guide")
    canvas.drawRightString(A4[0] - doc.rightMargin, 12 * mm, str(doc.page))
    canvas.restoreState()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    ap.add_argument("--src", default=SRC)
    ap.add_argument("--out", default=OUT)
    a = ap.parse_args()
    register_fonts()
    with open(a.src, encoding="utf-8") as f:
        md = f.read()
    doc = SimpleDocTemplate(a.out, pagesize=A4, leftMargin=18 * mm, rightMargin=18 * mm, topMargin=16 * mm,
                            bottomMargin=20 * mm, title="EcoFrames Show Player: operator guide",
                            author="EcoFrames", subject="Οδηγός χειριστή / operator guide")
    try:
        flows, pictures = parse(md, doc.width, os.path.dirname(os.path.abspath(a.src)))
    except FileNotFoundError as e:
        sys.exit(f"make_operator_guide: {e}")
    doc.build(flows, onFirstPage=footer, onLaterPages=footer)
    print(f"written: {a.out} ({doc.page} pages, {len(pictures)} pictures)")


if __name__ == "__main__":
    main()
