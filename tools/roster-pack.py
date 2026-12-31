#!/usr/bin/env python3
"""Roster packs (docs/PACKS.md), a folder each with a pack.json.

tools/roster-pack.py sum <folder>...           writes the checksums of the pack's files into its pack.json
tools/roster-pack.py check <folder>...         tells whether they fit
tools/roster-pack.py zip <folder> <out> [logos]    the pack as one file, with the logos of its teams"""
import hashlib, json, sys, zipfile
from pathlib import Path

FILES = ["teams.db", "key.db", "att.db", "career.db", "season.db", "homepals.bin", "awaypals.bin"]


def sums(folder):
    return {name: hashlib.sha256((folder / name).read_bytes()).hexdigest() for name in FILES}


def text(info):
    """One line for a team or a kit, so that a change is easy to see."""
    line = lambda v: json.dumps(v, ensure_ascii=False)
    rows = []
    for key, value in info.items():
        if key == "teams":
            value = "[\n" + ",\n".join("\t\t" + line(v) for v in value) + "\n\t]"
        elif key in ("kits", "files"):
            value = "{\n" + ",\n".join(f"\t\t{line(k)}: {line(v)}" for k, v in value.items()) + "\n\t}"
        else:
            value = line(value)
        rows.append(f"\t{line(key)}: {value}")
    return "{\n" + ",\n".join(rows) + "\n}\n"


def logos(folder, tags):
    """The files of the first tag, and those of the second for teams without one: under the first one's name."""
    found = {}
    for tag in reversed(tags):
        mine = {}
        for path in sorted(folder.glob(tag + "-*")):
            if path.suffix in (".svg", ".png", ".webp"):
                mine.setdefault(path.stem[len(tag) + 1:].split("-")[0], []).append(path)
        found.update(mine)
    return [(f"{tags[0]}-{p.name.split('-', 1)[1]}", p) for paths in found.values() for p in paths]


def main(args):
    if len(args) < 2 or args[0] not in ("sum", "check", "zip"):
        sys.exit(__doc__)
    if args[0] == "zip":
        folder, out = Path(args[1]), Path(args[2])
        info = json.loads((folder / "pack.json").read_text())
        if info.get("files") != sums(folder):
            sys.exit(f"{folder}: the checksums do not fit (tools/roster-pack.py sum)")
        codes = {team["code"] for team in info["teams"]} | set(info["kits"])
        files = [(name, folder / name) for name in ["pack.json"] + FILES]
        if len(args) > 3:
            tags = [info["tag"]] + ([info["logos_also"]] if "logos_also" in info else [])
            files += [("logos/" + name, path) for name, path in logos(Path(args[3]), tags)
                      if len(tags) == 1 or name.split("-", 1)[1].split(".")[0].split("-")[0] in codes]
            # what a team wears on its chest in place of its logo (view/hd/crests.gd)
            files += [("logos/" + path.name, path) for path in sorted(Path(args[3]).glob("*-chest*"))
                      if path.name.split("-chest")[0] in codes]
        out.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as archive:
            for name, path in files:        # the same files make the same zip
                entry = zipfile.ZipInfo(f"{info['id']}/{name}")
                entry.external_attr = 0o644 << 16
                archive.writestr(entry, path.read_bytes(), zipfile.ZIP_DEFLATED, 9)
        print(f"{out}: {len(files)} files, {out.stat().st_size / 1e6:.1f} MB")
        return
    bad = 0
    for folder in map(Path, args[1:]):
        info = json.loads((folder / "pack.json").read_text())
        if args[0] == "sum":
            info["files"] = sums(folder)
            (folder / "pack.json").write_text(text(info), encoding="utf-8")
        elif info.get("files") != sums(folder):
            print(f"{folder}: the checksums do not fit", file=sys.stderr)
            bad = 1
    sys.exit(bad)


main(sys.argv[1:])
