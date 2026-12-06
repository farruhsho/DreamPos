"""Renders sticker PDFs to PNG the way a thermal label printer sees them.

Usage: python tool/render_stickers.py <folder with *.pdf>
Writes <name>_<page>.png at 203 dpi (a thermal head: black dots only,
threshold at 50 %) and <name>_sheet.png with every page side by side,
scaled up 3x for a screen. Needs PyMuPDF (`pip install pymupdf`) and Pillow.
"""
import glob
import os
import sys

import fitz  # PyMuPDF
from PIL import Image

folder = sys.argv[1]
for pdf in sorted(glob.glob(os.path.join(folder, '*.pdf'))):
    base = pdf[:-4]
    doc = fitz.open(pdf)
    pages = []
    for i, page in enumerate(doc):
        pix = page.get_pixmap(dpi=203, colorspace=fitz.csGRAY)
        img = Image.frombytes('L', (pix.width, pix.height), pix.samples)
        # A thermal head prints a dot or nothing.
        img = img.point(lambda v: 0 if v < 128 else 255, '1').convert('L')
        img.save(f'{base}_{i}.png')
        pages.append(img)
    if not pages:
        continue
    gap = 12
    width = sum(p.width for p in pages) + gap * (len(pages) + 1)
    height = max(p.height for p in pages) + 2 * gap
    sheet = Image.new('L', (width, height), 170)
    x = gap
    for p in pages:
        sheet.paste(p, (x, gap))
        x += p.width + gap
    sheet = sheet.resize((sheet.width * 3, sheet.height * 3), Image.NEAREST)
    sheet.save(f'{base}_sheet.png')
    print(os.path.basename(base), len(pages), 'pages')
