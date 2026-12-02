#!/usr/bin/env python3
"""Generate SVG artwork from the same pixel layout used by the live Spoon."""
import html
import json
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXPORT = r'''
local b = dofile("Mend.spoon/brand.lua")
local function json(v)
  if type(v)=="string" then return string.format("%q",v) end
  if type(v)=="number" or type(v)=="boolean" then return tostring(v) end
  local out={}
  if #v>0 then
    for _,x in ipairs(v) do out[#out+1]=json(x) end
    return "["..table.concat(out,",").."]"
  end
  for k,x in pairs(v) do out[#out+1]=json(k)..":"..json(x) end
  return "{"..table.concat(out,",").."}"
end
io.write(json({palette=b.palette,active=b.pattern(true),paused=b.pattern(false),
 on=b.layout(true,"22:42"),off=b.layout(false,"22:42"),icon=b.layout(true)}))
'''


def data():
    lua = shutil.which('luajit') or shutil.which('lua')
    if not lua and Path('/opt/homebrew/bin/luajit').is_file():
        lua = '/opt/homebrew/bin/luajit'
    if not lua:
        raise SystemExit('Lua or LuaJIT is required to regenerate the artwork.')
    return json.loads(subprocess.check_output([lua, '-e', EXPORT], cwd=ROOT))


def color(value):
    return '#' + ''.join(f'{round(value[key] * 255):02x}' for key in ('red', 'green', 'blue'))


def rect(x, y, width, height, fill, radius=0):
    return f'<rect x="{x}" y="{y}" width="{width}" height="{height}" rx="{radius}" fill="{fill}"/>'


def pixels(rows, x, y, cell, ivory, mint):
    return ''.join(rect(x + col * cell, y + row * cell, cell, cell,
                        mint if mark == '+' else ivory)
                   for row, line in enumerate(rows) for col, mark in enumerate(line) if mark != '.')


def layout_pixels(layout, x, y, scale, fill):
    return ''.join(rect(x + p['x'] * scale, y + p['y'] * scale,
                        p['w'] * scale, p['h'] * scale, fill) for p in layout['pixels'])


def text(x, y, value, size=18, fill='#e8f0e0', weight=400):
    return (f'<text x="{x}" y="{y}" fill="{fill}" font-size="{size}" font-weight="{weight}" '
            f'font-family="-apple-system,BlinkMacSystemFont,Helvetica,Arial,sans-serif">{html.escape(value)}</text>')


def svg(width, height, content, label):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
            f'viewBox="0 0 {width} {height}" role="img" aria-label="{html.escape(label)}">'
            f'<title>{html.escape(label)}</title>{content}</svg>\n')


def main():
    d = data()
    ink, ivory, mint = (color(d['palette'][key]) for key in ('ink', 'ivory', 'mint'))
    assets = ROOT / 'docs/assets'
    assets.mkdir(parents=True, exist_ok=True)
    icon = rect(48, 48, 928, 928, ink, 214) + pixels(d['active'], 176, 176, 96, ivory, mint)
    (assets / 'icon.svg').write_text(svg(1024, 1024, icon, 'Mend: a small pixel patch'))

    # Rim's existing mark is shown only to explain the shared visual family.
    rim = ['..+++..', '.#.....', '#......', '#.....#', '#.....#', '.#...#.', '..###..']
    content = rect(0, 0, 1000, 660, '#0d1117', 24)
    content += rect(56, 52, 204, 204, ink, 46) + pixels(d['active'], 84, 80, 21, ivory, mint)
    content += text(300, 112, 'Mend', 62, ivory, 700)
    content += text(303, 153, 'A small repair. A little more time.', 19, '#a8b6ad')
    content += text(303, 195, '7 × 7 grid  ·  2pt cells  ·  Retina-ready', 17, mint)
    content += text(303, 226, 'Same pixel size and weight. A different little repair.', 16, '#a8b6ad')
    content += rect(792, 64, 92, 92, ink, 20) + pixels(rim, 807, 79, 9, ivory, mint)
    content += rect(892, 64, 92, 92, ink, 20) + pixels(d['active'], 907, 79, 9, ivory, mint)
    content += text(820, 182, 'Rim', 16) + text(914, 182, 'Mend', 16)

    content += text(58, 300, 'MENU BAR  /  2×', 13, '#a8b6ad', 600)
    for y, bg, fg in [(322, '#27332f', ivory), (394, '#e8eee6', ink)]:
        content += rect(56, y, 928, 54, bg, 12)
        content += text(80, y + 34, 'Finder    File    Edit    View', 17, fg)
        content += pixels([r.replace('+', '#') for r in rim], 720, y + 13, 4, fg, fg)
        content += layout_pixels(d['on'], 802, y + 9, 2, fg)

    content += text(58, 500, 'THE EDGE CHANGES. THE CLOCK STAYS.', 13, '#a8b6ad', 600)
    for x, key, label in [(56, 'on', 'Protection on'), (374, 'off', 'Protection off'), (692, 'icon', 'Clock hidden')]:
        content += rect(x, 520, 292, 100, ink, 16)
        content += layout_pixels(d[key], x + 28, 538, 2, ivory)
        content += text(x + 28, 600, label, 15, '#a8b6ad')
    (assets / 'brand-preview.svg').write_text(svg(1000, 660, content, 'Mend and Rim pixel family design preview'))
    print('Generated docs/assets/icon.svg and docs/assets/brand-preview.svg from the live pixel layout.')


if __name__ == '__main__':
    main()
