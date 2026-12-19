"""Render every icon from mark.svg. Needs: pip install playwright (Chromium)."""
import pathlib
from playwright.sync_api import sync_playwright
R = pathlib.Path(__file__).resolve().parents[1]
mark = (R/'design/mark.svg').read_text()
inner = mark[mark.index('>')+1:mark.rindex('</svg>')]
BG = '<defs><linearGradient id="g" x1="0" y1="0" x2=".7" y2="1"><stop stop-color="#FF8A3D"/><stop offset="1" stop-color="#FF4B2E"/></linearGradient></defs>'
def icon(radius=0, scale=.8):
    o = 50-50*scale
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">{BG}<rect width="100" height="100" rx="{radius}" fill="url(#g)"/><g transform="translate({o} {o+.4}) scale({scale})">{inner}</g></svg>'
(R/'docs/icon.svg').write_text(icon(24))
jobs = [
 ('App/Assets.xcassets/AppIcon.appiconset/Icon.png', icon(), 1024, False),
 ('App/Assets.xcassets/Mark.imageset/Mark.png', icon(), 256, False),
 ('docs/apple-touch-icon.png', icon(), 180, False),
 ('docs/favicon-32.png', icon(24,.9), 32, True),
]
with sync_playwright() as p:
    b = p.chromium.launch()
    for path, svg, size, alpha in jobs:
        page = b.new_page(viewport={'width':size,'height':size})
        page.set_content(f'<style>*{{margin:0}}svg{{display:block;width:{size}px}}</style>{svg}')
        page.screenshot(path=str(R/path), omit_background=alpha)
    b.close()
from PIL import Image
for path, *_ , alpha in jobs:
    if not alpha: Image.open(R/path).convert('RGB').save(R/path)

# The picture shown when someone shares the website.
with sync_playwright() as p:
    b = p.chromium.launch(); page = b.new_page(viewport={'width':1200,'height':630}, color_scheme='light')
    page.goto((R/'docs/index.html').as_uri())
    page.evaluate("""() => { const h = document.querySelector('h1'), s = document.querySelector('.shelf');
      document.body.replaceChildren(h, s); document.body.style.cssText += ';padding:0;height:630px;overflow:hidden';
      h.style.cssText = 'font-size:128px;margin:44px 56px 40px'; }""")
    page.evaluate('document.fonts.ready'); page.wait_for_timeout(700)
    page.screenshot(path=str(R/'docs/share.png')); b.close()
