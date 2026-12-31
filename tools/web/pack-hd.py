#!/usr/bin/env python3
"""Makes the HD graphics, for the browser and the desktop game, from hd/pack/, the player's own game
files (hd-originals.gd) and, where they are there, private/logos/ and private/faces/.

build/hd-web/pack   the pack itself, which the game in the editor reads too
build/hd-web/site   what the site serves as hd/: index.json, and the files in
                    parts named by their SHA-256; and the pack as one zip for the desktop
                    game (view/hd/HdInstall.gd)

Does nothing when neither the art nor these tools changed. The result holds game
art and team logos, so it is served like the game files: locally or by invitation.

tools/web/pack-hd.py                   makes it
tools/web/pack-hd.py refresh hd_pack   makes hd/pack anew from a large pack"""
import concurrent.futures, gzip, hashlib, json, os, shutil, subprocess, sys, tempfile, zipfile, zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE, LOGOS, OUT = ROOT / "hd/pack", ROOT / "private/logos", ROOT / "build/hd-web"
PART = 2 * 1024 * 1024
ZIP = "nhl95-hd.zip"
JOBS = max(4, (os.cpu_count() or 4) - 2)
# The quality of the pictures (cwebp), or that and the quality of their transparency. Those that hold numbers for a shader, and the small ones, are exact.
LOSSY = {"art/rink": 92, "art/fans-front": (88, 85), "art/fans-side": (88, 85), "art/fans-back": (88, 85), "art/goals": (90, 70), "art/knit": 75,
         "materials/hockey": 85, "official": 92, "stage5/official": 92, "baked/shared-0": 92}
LOGO = 90
# The players' faces from photos (tools/faces.sh) go along: the site is private and by invitation only.
# NHL95_HD_FACES=0 leaves them out, for a copy that goes anywhere else.
FACES = ROOT / "private/faces" if os.environ.get("NHL95_HD_FACES") != "0" and (ROOT / "private/faces/faces.json").exists() else None
# HdAssets.PAINTED
PAINTED = ("art/bench.png", "bowl/bench-*.png", "bowl/crowd-*.png", "shortstick/*.png")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def fingerprint():
    h = hashlib.sha256()
    tools = [Path(__file__), Path(__file__).with_name("hd-images.gd"), Path(__file__).with_name("hd-originals.gd"), ROOT / "view/hd/crests.gd"]
    faces = [FACES / "faces.json"] + sorted(FACES.glob("*.png")) if FACES else []
    for path in tools + sorted(p for p in SOURCE.rglob("*") if p.is_file()) + logo_files() + faces:
        h.update(path.name.encode() + path.read_bytes())
    h.update(str(shutil.which("cwebp") is not None).encode())
    return h.hexdigest()


def logo_files():
    return sorted(p for p in LOGOS.glob("*-*") if p.suffix in (".svg", ".png") and p.name != "in-use.png")


def webp(path, pack, lossy=LOSSY):
    """The picture as WebP in place of the PNG. Clear pixels keep their color where the picture is exact."""
    name = path.relative_to(pack).with_suffix("").as_posix()
    quality = lossy.get(name, LOGO if name.startswith(("logos/", "faces/")) and "-chest" not in name else None)
    color, clear = quality if isinstance(quality, tuple) else (quality, 100)
    how = ["-exact", "-z", "8"] if quality is None else ["-q", str(color), "-m", "6", "-sharp_yuv", "-alpha_q", str(clear)]
    subprocess.run(["cwebp", "-quiet", *how, path, "-o", path.with_suffix(".webp")], check=True)
    path.unlink()


def model(path):
    """The 3D players with Brotli in place of deflate (view/hd/live.gd reads both)."""
    data = path.read_bytes()
    if data[:8] != b"NHL95LV1":
        sys.exit(f"{path}: not the model of the players")
    small = subprocess.run(["brotli", "-q", "11", "-w", "24", "-c"], input=zlib.decompress(data[12:]), capture_output=True, check=True).stdout
    path.write_bytes(b"NHL95LV2" + data[8:12] + small)


def godot(script, *args, done):
    program = os.environ.get("NHL_GODOT") or subprocess.run([ROOT / "tools/find-godot.sh"], capture_output=True, text=True, check=True).stdout.strip()
    if not (ROOT / ".godot/global_script_class_cache.cfg").exists():     # a fresh checkout
        subprocess.run([program, "--headless", "--path", ROOT, "--import"], capture_output=True)
    (ROOT / "tmp").mkdir(exist_ok=True)
    said = subprocess.run([program, "--headless", "--path", ROOT, "--audio-driver", "Dummy", "--log-file", ROOT / f"tmp/{Path(script).stem}.log",
                           "--script", script, "--", *args], capture_output=True, text=True)
    if done not in said.stdout:
        sys.exit(said.stdout + said.stderr)


def smaller(folder, lossy=LOSSY):
    """The PNG files as WebP. Without cwebp they stay, and the game reads them as well."""
    if not shutil.which("cwebp"):
        print("cwebp is not installed (brew install webp): the pictures stay larger")
        return
    with concurrent.futures.ThreadPoolExecutor(JOBS) as pool:
        list(pool.map(lambda path: webp(path, folder, lossy), sorted(folder.rglob("*.png"))))


def make_pack(pack):
    shutil.copytree(SOURCE, pack)
    godot("tools/web/hd-originals.gd", pack, done="HD ORIGINALS DONE")
    (pack / "baked/shared-0.webp").unlink()     # now a PNG
    if logo_files():
        godot("tools/web/hd-images.gd", "logos", LOGOS, pack, done="HD IMAGES DONE")
    if FACES:
        (pack / "faces").mkdir()
        shutil.copy(FACES / "faces.json", pack / "faces")
        for man in json.loads((FACES / "faces.json").read_text())["faces"].values():
            for kind in ("file", "photo"):
                if man.get(kind) and (FACES / man[kind]).exists():
                    shutil.copy(FACES / man[kind], pack / "faces")
    smaller(pack)
    # The manifests of hd/pack only name the files. The stamp, which ties the parts together, stays.
    for folder in (pack, pack / "stage5", pack / "live"):
        info = json.loads((folder / "manifest.json").read_text())
        names = [n if (folder / n).exists() else str(Path(n).with_suffix(".png")) for n in info["files"]]
        info["files"] = {name: sha((folder / name).read_bytes()) for name in names}
        (folder / "manifest.json").write_text(json.dumps(info))


def refresh(large):
    """hd/pack from a new large pack (tools/pack-hd.py, docs/HD.md), without what is the original game's own."""
    for tool in ("cwebp", "brotli"):
        if not shutil.which(tool):
            sys.exit(f"This needs {tool} (brew install webp brotli)")
    with tempfile.TemporaryDirectory(dir=ROOT / "tmp") as folder:
        pack = Path(folder) / "pack"
        shutil.copytree(large, pack, ignore=shutil.ignore_patterns("players.bin", ".*", "3-0-*", "14-1-*"))
        godot("tools/web/hd-images.gd", "small", large, pack, done="HD IMAGES DONE")
        for pattern in PAINTED:
            for path in pack.glob(pattern):
                path.unlink()
        smaller(pack, {**LOSSY, "baked/shared-0": None})
        model(pack / "live/live.bin")
        for part in ("", "stage5", "live"):
            info = json.loads((pack / part / "manifest.json").read_text())
            names = [n if (pack / part / n).exists() else str(Path(n).with_suffix(".webp")) for n in info["files"]]
            made = lambda n: part == "" and n.startswith(("baked/3-0-", "baked/14-1-"))      # by hd-originals.gd
            info["files"] = [n for n in names if made(n) or (pack / part / n).exists()]
            if part == "":
                info["version"] = 3     # HdAssets.VERSIONS: only with the live players
            (pack / part / "manifest.json").write_text(json.dumps(info, indent=1) + "\n")
        shutil.rmtree(SOURCE)
        shutil.copytree(pack, SOURCE)
    print("hd/pack is made anew from", large)


def make_site(pack, site):
    site.mkdir(parents=True)
    files = []
    for path in sorted(p for p in pack.rglob("*") if p.is_file()):
        whole = data = path.read_bytes()
        # The text and the measures: packed, and unpacked again by hd.js.
        small = gzip.compress(whole, 9, mtime=0)
        tight = len(small) < len(whole) * .95
        if tight:
            data = small
        parts = []
        for at in range(0, len(data), PART):
            part = data[at:at + PART]
            (site / sha(part)).write_bytes(part)
            parts.append([sha(part), len(part)])
        files.append({"path": path.relative_to(pack).as_posix(), "size": len(whole), "parts": parts, **({"gz": True} if tight else {})})
    # The same files make the same zip.
    with zipfile.ZipFile(site / ZIP, "w", zipfile.ZIP_STORED) as archive:
        for file in files:
            entry = zipfile.ZipInfo("hd_pack/" + file["path"])
            entry.external_attr = 0o644 << 16
            archive.writestr(entry, (pack / file["path"]).read_bytes(), zipfile.ZIP_DEFLATED if file.get("gz") else zipfile.ZIP_STORED, 9)
    (site / "index.json").write_text(json.dumps({"format": 2, "files": files, "zip": [ZIP, (site / ZIP).stat().st_size]}))
    return sum(part[1] for f in files for part in f["parts"]), len(files)


def main():
    if sys.argv[1:2] == ["refresh"] and len(sys.argv) == 3:
        return refresh(Path(sys.argv[2]).resolve())
    mark, now = OUT / "made-from", fingerprint()
    if mark.exists() and mark.read_text() == now:
        print("The browser's HD pack is up to date.")
        return
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    make_pack(OUT / "pack")
    size, count = make_site(OUT / "pack", OUT / "site")
    mark.write_text(now)
    print(f"The browser's HD pack: {size / 1e6:.1f} MB in {count} files")


if __name__ == "__main__":
    main()
