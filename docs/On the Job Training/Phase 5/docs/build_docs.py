#!/usr/bin/env python3
# =============================================================================
# File    : docs/build_docs.py
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Markdown (docs/*.md) -> HTML -> A4 PDF with Chromium (Playwright).
#           Placeholders {{NAME}} are filled from docs/fill.json.
# Use     : python3 docs/build_docs.py   (Study Guide VI + EN, Run Guide, Quick Reference)
# =============================================================================
import json, os, re, sys
import markdown
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
CSS = r"""
@page { size: A4; margin: 18mm 16mm 18mm 16mm; }
html { font-size: 10pt; }
body { font-family: 'Inter', 'DejaVu Sans', sans-serif; color: #1f1f1f; line-height: 1.5; }
h1 { font-family: 'Lora', 'DejaVu Serif', serif; font-weight: 600; font-size: 22pt; line-height: 1.2; margin: 0 0 4pt 0; }
h2 { font-family: 'Lora', 'DejaVu Serif', serif; font-weight: 600; font-size: 15pt; margin: 18pt 0 6pt 0;
     padding-top: 4pt; border-top: 0.6pt solid #d0d0d0; break-after: avoid; }
h3 { font-family: 'Lora', 'DejaVu Serif', serif; font-weight: 600; font-size: 12pt; margin: 12pt 0 4pt 0; break-after: avoid; }
p { margin: 4pt 0 6pt 0; text-align: left; }
p.byline { color: #555; margin-bottom: 14pt; }
span.chip { background: #eeeeee; border-radius: 3pt; padding: 1pt 5pt; font-size: 9pt; }
code { font-family: 'Liberation Mono', 'DejaVu Sans Mono', monospace; font-size: 8.6pt; background: #f2f2f2;
       padding: 0 2pt; border-radius: 2pt; }
pre { background: #f5f5f5; border: 0.5pt solid #e0e0e0; border-radius: 3pt; padding: 6pt 8pt; overflow-x: hidden;
      white-space: pre-wrap; word-break: break-word; break-inside: avoid; margin: 5pt 0 8pt 0; }
pre code { background: none; padding: 0; font-size: 8.2pt; line-height: 1.38; }
table { border-collapse: collapse; width: 100%; margin: 5pt 0 9pt 0; font-size: 8.7pt; break-inside: auto; }
thead { display: table-header-group; }
tr { break-inside: avoid; }
th { background: #ececec; font-weight: 600; text-align: left; }
th, td { border: 0.5pt solid #c8c8c8; padding: 3pt 5pt; vertical-align: top; }
td code, th code { font-size: 8pt; }
ul, ol { margin: 3pt 0 6pt 0; padding-left: 16pt; }
li { margin: 1.5pt 0; }
figure { margin: 8pt 0 10pt 0; text-align: center; break-inside: avoid; }
figure img { max-width: 100%; border: 0.5pt solid #dddddd; }
figcaption { font-size: 8.5pt; color: #555; margin-top: 3pt; text-align: center; }
strong { font-weight: 600; }
.toc { columns: 2; column-gap: 18pt; font-size: 9pt; margin: 6pt 0 10pt 0; }
.toc ul { list-style: none; padding-left: 0; margin: 0; }
.toc ul ul { padding-left: 10pt; }
.toc a { color: #1f1f1f; text-decoration: none; }
"""


def build(md_files, out_pdf, title, fill, lang='vi'):
    text = '\n\n'.join(open(os.path.join(HERE, f), encoding='utf-8').read() for f in md_files)
    for k, v in fill.items():
        text = text.replace('{{' + k + '}}', v)
    left = re.findall(r'\{\{[A-Z_]+\}\}', text)
    if left:
        print('WARNING: placeholders not filled:', sorted(set(left)))
    md = markdown.Markdown(extensions=['tables', 'fenced_code', 'md_in_html', 'toc', 'attr_list'],
                           extension_configs={'toc': {'toc_depth': '2-2'}})
    body = md.convert(text)
    # markdown is not parsed inside raw HTML blocks: turn `code` in captions into <code>
    body = re.sub(r'<figcaption>(.*?)</figcaption>',
                  lambda m: '<figcaption>' + re.sub(r'`([^`]+)`', r'<code>\1</code>', m.group(1)) + '</figcaption>',
                  body, flags=re.S)
    # table of contents after the summary section's first paragraph block: put it after the byline
    toc = '<div class="toc"><strong>' + ('Contents' if lang == 'en' else 'Mục lục') + '</strong>' + md.toc + '</div>'
    body = body.replace('</p>', '</p>' + toc, 1) if 'class="byline"' in body else toc + body
    html = f'<!DOCTYPE html><html lang="{lang}"><head><meta charset="utf-8"><title>{title}</title><style>{CSS}</style></head><body>{body}</body></html>'
    out_html = os.path.join(HERE, os.path.splitext(os.path.basename(out_pdf))[0] + '.html')
    open(out_html, 'w', encoding='utf-8').write(html)
    header = (f'<div style="font-family:Inter,sans-serif;font-size:7pt;color:#777;width:100%;padding:0 16mm;">{title}</div>')
    footer = ('<div style="font-family:Inter,sans-serif;font-size:7pt;color:#777;width:100%;padding:0 16mm;text-align:right;">'
              'Page <span class="pageNumber"></span> of <span class="totalPages"></span></div>')
    with sync_playwright() as p:
        b = p.chromium.launch()
        pg = b.new_page()
        pg.goto('file://' + out_html)
        pg.wait_for_timeout(500)
        pg.pdf(path=out_pdf, format='A4', print_background=True, display_header_footer=True,
               header_template=header, footer_template=footer,
               margin={'top': '18mm', 'bottom': '16mm', 'left': '16mm', 'right': '16mm'})
        b.close()
    print('wrote', out_pdf)


if __name__ == '__main__':
    fill = json.load(open(os.path.join(HERE, 'fill.json'), encoding='utf-8')) if os.path.exists(os.path.join(HERE, 'fill.json')) else {}
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'out')
    os.makedirs(out, exist_ok=True)
    build(['study_vi_part1.md', 'study_vi_part2.md', 'study_vi_part3.md', 'study_vi_part4.md', 'study_vi_part5.md', 'study_vi_part6.md', 'study_vi_part7.md', 'study_vi_part8.md', 'study_vi_part9.md', 'study_vi_part10.md', 'study_vi_part11.md', 'study_vi_part12.md', 'study_vi_part13.md'],
          os.path.join(out, 'P5_Study_Guide_VI_SE203519.pdf'), 'P5 RISC8 AXI4-Lite SoC: Study guide toàn diện (Rev 3.1)', fill)
    build(['run_vi.md'], os.path.join(out, 'P5_Run_Guide_VI_SE203519.pdf'), 'P5 Run Guide (VI, Rev 3.1): Ubuntu → GDS → PYNQ-Z2', fill)
    fill_en = json.load(open(os.path.join(HERE, 'fill_en.json'), encoding='utf-8'))
    build(['study_en_part1.md', 'study_en_part2.md', 'study_en_part3.md', 'study_en_part4.md', 'study_en_part5a.md',
           'study_en_part5b.md', 'study_en_part5c.md', 'study_en_part5d.md', 'study_en_part6.md', 'study_en_part7.md',
           'study_en_part8.md', 'study_en_part9.md', 'study_en_part10.md', 'study_en_part11.md', 'study_en_part12.md', 'study_en_part13.md'],
          os.path.join(out, 'P5_Study_Guide_EN_SE203519.pdf'), 'P5 RISC8 AXI4-Lite SoC: Complete Study Guide (Rev 3.1)', fill_en, 'en')
    build(['quickref_vi.md'], os.path.join(out, 'P5_Quick_Reference_VI_SE203519.pdf'), 'P5 Quick Reference (VI, Rev 3.1): lệnh A tới Z và bằng chứng signoff', fill)
