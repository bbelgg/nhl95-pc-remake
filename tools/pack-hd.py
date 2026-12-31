"""Assemble the optional local desktop artwork. No original data is committed."""
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

stage, demo = (Path(arg).resolve() for arg in sys.argv[1:3])
root = Path(__file__).resolve().parents[1]
out = root / "hd_pack"
out.mkdir(exist_ok=True)
(out / ".gdignore").touch()
files = {}

def add(src, dest):
    path = out / dest
    path.parent.mkdir(exist_ok=True, parents=True)
    shutil.copyfile(src, path)
    note(dest)

def note(dest):
    path = out / dest
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    files[dest] = digest.hexdigest()

for name in ["official.png", "official.json", "materials/hockey.png", "src/inventory.json"]:
    add(stage/name, name)
for name in ["fans-back", "fans-front", "fans-side", "rink", "knit", "goals"]:
    add(stage.parent/"native-hd-v11/art"/(name+".png"), "art/"+name+".png")
for name in ["manifest.json", "near.png", "far.png", "crowd-3.png", "bench-3-0.png", "bench-14-1.png"]:
    add(demo/"assets/hd/bowl"/name, "bowl/"+name)
baked = demo/"assets/hd/baked"
for name in ["3-0", "14-1", "shared", "motion", "celebrate", "keeper", "cover", "set_turn", "dive", "dive_side", "dive_return", "release"]:
    add(baked/(name+".json"), "baked/"+name+".json")
    if name in ("3-0", "14-1", "shared"):
        pages = {r[0] for r in json.loads((baked/(name+".json")).read_text()).values() if len(r)<=7 or not r[7]}
        for n in pages:
            file = f"{name}-{n}.png"
            add(baked/file, "baked/"+file)
add(baked/"numbers.png", "baked/numbers.png")
# Both teams share the light set: colour and print pages 0 and 1.
folder = out/"shortstick"
folder.mkdir(exist_ok=True)
for n in range(2):
    add(stage/f"art/shortstick/color{n}.png", f"shortstick/color{n}.png")
    add(stage/f"materials/shortstick/uv{n}.png", f"shortstick/uv{n}.png")
for name in ("book", "margins"):
    table = json.loads((stage/f"art/shortstick/{name}.json").read_text())
    assert len(table) == 84
    shared = {key: table[key.replace("14-1", "3-0")] for key in table}
    assert name != "book" or {place[0] for place in shared.values()} == {0, 1}
    (folder/f"{name}.json").write_text(json.dumps(shared))
    note(f"shortstick/{name}.json")
for name in ("color2", "color3", "uv2", "uv3"):
    (folder/f"{name}.png").unlink(missing_ok=True)
godot = subprocess.run([root/"tools/find-godot.sh"], capture_output=True, text=True, check=True).stdout.strip()
def bake(tool, src, dest):
    subprocess.run([godot, "--headless", "--path", root, "--script", "tools/"+tool, "--", src, out/dest], check=True)
    note(dest)
bake("pack-bench.gd", stage.parent/"native-hd-v11/art/bench.png", "art/bench.png")
# The players come last: the tool reads the geometry copied above.
bake("pack-players.gd", stage/"tmp/players.bin", "players.bin")
with (out/"players.bin").open("rb") as bank:
    stamp=bank.readline(80).decode().strip()
assert len(stamp)==64
manifest=out/"manifest.json"
tmp=manifest.with_suffix(".tmp")
tmp.write_text(json.dumps(dict(version=2,stamp=stamp,files=files),indent=2)+"\n")
tmp.replace(manifest)
print(f"Built {out} with {len(files)} local resources")
