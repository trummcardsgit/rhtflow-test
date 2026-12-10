from pathlib import Path
from PIL import Image
import shutil
root = Path("source/cloud/public")
overlay = Path("flowi")
def replace(path, old, new):
    p = root / path
    s = p.read_text(encoding="utf-8")
    if s.count(old) != 1:
        raise RuntimeError(f"Unexpected FLOWI anchor: {path}: {old}")
    p.write_text(s.replace(old, new), encoding="utf-8")
for name in ("flowi.js", "flowi.css", "flowi-setup.html"):
    shutil.copyfile(overlay / name, root / name)
for name in ("vice", "winter", "space"):
    with Image.open(overlay / (name + ".webp")) as im:
        im.load()
        im.convert("RGB").save(root / ("flowi-" + name + ".webp"), "WEBP", quality=94)
# Keep avatar-frames.css last: existing browser regression contract.
replace("index.html", '<link rel="stylesheet" href="./avatar-frames.css">', '<link rel="stylesheet" href="./flowi.css"><link rel="stylesheet" href="./avatar-frames.css">')
replace("index.html", "</body>", '<script type="module" src="./flowi.js"></script></body>')
replace("index.html", "connect-src 'self'", "connect-src 'self' http://127.0.0.1:11435 https://flowi.rhtflow.test:11435")
replace("sw.js", 'const CACHE=CACHE_PREFIX+"v2.2.64', 'const CACHE=CACHE_PREFIX+"v2.2.66')
replace("sw.js", "const ASSETS=[", 'const ASSETS=["./flowi.js","./flowi.css","./flowi-vice.webp","./flowi-winter.webp","./flowi-space.webp","./flowi-setup.html",')
replace("season-design.js", 'root.classList.toggle("tp-season-active",!!d);', 'root.classList.toggle("tp-season-active",!!d);root.dataset.flowiSeason=String(d?.name||"");')
replace("app.js", 'state.user=user||null;readTrophyPrefs();', 'state.user=user||null;document.dispatchEvent(new Event("flowi-auth-boundary"));readTrophyPrefs();')
# Update the explicit TEST stylesheet-order contract without removing any assertions.
test = root.parent / "tests" / "vice-city-theme-smoke.mjs"
s = test.read_text(encoding="utf-8")
old = '"./avatar-frames.css"],"Original theme and career styles remain first, enterprise and season styles layer on top"'
new = '"./flowi.css","./avatar-frames.css"],"Original theme and career styles remain first, FLOWI and existing styles layer on top, avatar frames remain last"'
if s.count(old) != 1:
    raise RuntimeError("Unexpected stylesheet order assertion")
test.write_text(s.replace(old, new), encoding="utf-8")
print("FLOWI TEST 2.2.66 installed; production untouched")
