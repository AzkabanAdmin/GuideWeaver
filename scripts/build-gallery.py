"""Build the CurseForge gallery from real screenshots; never regenerate UI text.

Requires Pillow: python -m pip install pillow
Run from any directory: python scripts/build-gallery.py
"""
from pathlib import Path
import json
import zipfile
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'branding/screenshots/curseforge-v1.4.0'
OUT.mkdir(parents=True, exist_ok=True)
RAW = ROOT / 'Media/wow screenshots'
JOBS = [
    ('01-sidecar-guide-overview', RAW / 'WoWScrnShot_120726_181746.jpg', (0, 440, 790, 1070), 'Your guide, with the missing pieces.', 'Class quests, worthwhile chains, and woven steps beside RestedXP.'),
    ('02-inline-quest-and-item-tooltip', RAW / 'WoWScrnShot_120726_181750.jpg', (0, 440, 1080, 1070), 'See the reward before the detour.', 'Expand a quest chain and hover its rewards for live item stats.'),
    ('03-visual-chain-and-loot-window', RAW / 'WoWScrnShot_120726_181757.jpg', (0, 440, 1280, 1070), 'Follow the chain. Preview the loot.', 'Inspect each quest stage, see rewards ahead, and choose your next move.'),
    ('04-dungeon-prep-checklist', RAW / 'WoWScrnShot_120726_181817.jpg', (0, 440, 790, 1070), 'Arrive at the dungeon prepared.', 'See missing outdoor prerequisites separately from quests already ready.'),
    ('05-dungeon-inline-loot-and-journal-link', RAW / 'WoWScrnShot_120726_181819.jpg', (0, 440, 790, 1070), 'Plan the pre-chain. Pick your reward.', 'Preview dungeon quest loot and open the optional Forever Dungeon Journal.'),
    ('06-outleveled-chapter-bridge', ROOT / 'branding/screenshots/03-chapter-bridge.png', (0, 20, 760, 690), 'Outleveled the chapter? Move on cleanly.', 'Review filler, finish useful quests, and bridge into your next chapter.'),
]

def font(size, bold=False):
    filename = 'segoeuib.ttf' if bold else 'segoeui.ttf'
    return ImageFont.truetype(str(Path('C:/Windows/Fonts') / filename), size)

manifest = []
for name, source, box, title, caption in JOBS:
    with Image.open(source) as original:
        crop = original.convert('RGB').crop(box)
    # Chat is outside the two guide frames. Cover only those exterior pixels.
    draw = ImageDraw.Draw(crop)
    if name.startswith('02'):
        draw.rectangle((790, 440, crop.width, crop.height), fill='#10151d')
    elif name.startswith('03'):
        draw.rectangle((780, 577, crop.width, crop.height), fill='#10151d')
        draw.rectangle((1275, 0, crop.width, crop.height), fill='#10151d')
    # Keep one original pixel per output pixel: no AI reconstruction or resizing.
    canvas = Image.new('RGB', (1600, 1000), '#0b1119')
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((48, 42, 53, 118), fill='#40d5e6')
    draw.text((72, 34), 'GUIDEWEAVER', font=font(22, True), fill='#40d5e6')
    draw.text((70, 67), title, font=font(37, True), fill='#f0f4f8')
    x, y = (1600 - crop.width) // 2, 170 + (720 - crop.height) // 2
    draw.rounded_rectangle((x-12, y-12, x+crop.width+11, y+crop.height+11), radius=8, fill='#10151d', outline='#263e50', width=2)
    canvas.paste(crop, (x, y))
    draw.text((48, 920), caption, font=font(24), fill='#bdccd9')
    draw.text((48, 964), 'RestedXP + Questie  |  In-game capture  |  v1.4.0', font=font(16), fill='#75899b')
    target = OUT / (name + '.png')
    canvas.save(target, optimize=True)
    assert target.stat().st_size < 5_000_000, target
    manifest.append(dict(file=target.name, title=title, caption=caption, source=str(source.relative_to(ROOT)), crop=list(box), dimensions=[1600, 1000], bytes=target.stat().st_size))
    print(f'{target.name}: {target.stat().st_size:,} bytes')
    thumb = canvas.copy()
    thumb.thumbnail((640, 400))
    if 'contact' not in globals():
        contact = Image.new('RGB', (1280, 1200), '#0b1119')
    i = len(manifest)-1
    contact.paste(thumb, ((i % 2)*640, (i // 2)*400))

(OUT / 'gallery-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
contact.save(OUT / 'contact-sheet.jpg', quality=92)
bundle = ROOT / 'dist/GuideWeaver-v1.4.0-CurseForge-Media.zip'
bundle.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(bundle, 'w', zipfile.ZIP_DEFLATED) as archive:
    for row in manifest:
        archive.write(OUT / row['file'], row['file'])
    archive.write(OUT / 'gallery-manifest.json', 'gallery-manifest.json')
print(bundle)
