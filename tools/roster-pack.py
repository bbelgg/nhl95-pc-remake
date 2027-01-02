#!/usr/bin/env python3
"""Roster packs (docs/PACKS.md), a folder each with a pack.json. In place of a folder the ID of an installed pack will do.

tools/roster-pack.py sum <folder>...           writes into its pack.json the checksums of the pack's files, and how much
        it holds (logos, jerseys, statistics, faces, masks), which the game shows under Extras > Roster packs
tools/roster-pack.py check <folder>...         tells whether both fit
tools/roster-pack.py report <folder>...        what the pack has and what it lacks, to compare packs: logos, colors, statistics, faces
tools/roster-pack.py zip <folder> <out> [logos] [--faces]    the pack as one file, with the logos in its own folder
        logos/, or in another one. Teams without a logo get the one of the pack that logos_also names, from beside it.
        The faces, and the masks of the goalies, are made from other people's photos, so they go along only when asked for
A pack of readable files (`format` 2) has no checksums, and the game counts what it holds: for `check` and `report` the game
itself reads it and lists its mistakes (tools/check-pack.gd, needs Godot), and there is nothing to `sum`."""
import hashlib, json, shutil, struct, subprocess, sys, zipfile
from pathlib import Path

FILES = ["teams.db", "key.db", "att.db", "career.db", "season.db", "homepals.bin", "awaypals.bin"]
READABLE = ["teams.json", "players.csv", "lines.csv"]      # `format` 2
CLASSIC = "classic.json"        # small logos for the classic graphics (tools/classic-logos.sh), where there are any


def find(given):
    """The folder of a pack"""
    root = Path(__file__).resolve().parents[1]
    for place in (Path(given), root / "private/packs" / given, Path.home() / "Library/Application Support/Godot/app_userdata/NHL Hockey/packs" / given):
        if (place / "pack.json").exists():
            return place
    sys.exit(f"There is no roster pack {given}")


def readable(info):
    return info.get("format") == 2


def game_checks(folder):
    """Whether the game can use a pack of readable files, in its own words"""
    root = Path(__file__).resolve().parents[1]
    godot = subprocess.run([root / "tools/find-godot.sh"], capture_output=True, text=True).stdout.strip()
    if not godot:
        sys.exit("Godot 4 was not found (set NHL_GODOT): the game itself checks packs of readable files")
    done = subprocess.run([godot, "--headless", "--path", root, "--script", "tools/check-pack.gd", "--", folder.resolve()], capture_output=True, text=True)
    said = [line for line in done.stdout.splitlines() if line.startswith(str(folder.resolve()))]
    print("\n".join(said) or done.stdout + done.stderr)
    return done.returncode == 0 and bool(said)


def names(folder):
    about = folder / "pack.json"
    if about.exists() and readable(json.loads(about.read_text(encoding="utf-8"))):
        return [name for name in READABLE + [CLASSIC] if (folder / name).exists()]
    return FILES + ([CLASSIC] if (folder / CLASSIC).exists() else [])


def sums(folder):
    return {name: hashlib.sha256((folder / name).read_bytes()).hexdigest() for name in names(folder)}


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


def logos(places, tags):
    """The files of the first tag, and those of the second for teams without one: under the first one's name."""
    found = {}
    for tag in reversed(tags):
        mine = {}
        for path in sorted(p for place in places for p in place.glob(tag + "-*")):
            if path.suffix in (".svg", ".png", ".webp"):
                mine.setdefault(path.stem[len(tag) + 1:].split("-")[0], []).append(path)
        found.update(mine)
    return [(f"{tags[0]}-{p.name.split('-', 1)[1]}", p) for paths in found.values() for p in paths]


def faces(folder):
    """The faces of the pack (tools/faces.sh --pack): the list, and its pictures as WebP where cwebp is there."""
    book = folder / "faces.json"
    if not book.exists():
        sys.exit(f"{folder}: no faces")
    found = [("faces/faces.json", book.read_bytes())]
    if not shutil.which("cwebp"):
        print("cwebp is not installed (brew install webp): the faces stay larger")
    pictures = {Path(man[kind]).name for man in json.loads(book.read_text())["faces"].values() for kind in ("file", "photo") if man.get(kind)}
    for name in sorted(pictures):
        path = folder / name
        if not path.exists():
            sys.exit(f"{path} is missing")
        if shutil.which("cwebp"):
            data = subprocess.run(["cwebp", "-quiet", "-q", "90", "-m", "6", "-sharp_yuv", path, "-o", "-"], capture_output=True, check=True).stdout
            found.append((f"faces/{path.stem}.webp", data))
        else:
            found.append((f"faces/{name}", path.read_bytes()))
    return found


def masks(folder):
    """The goalies' masks of the pack (tools/masks.sh): the list, and its pictures as they are."""
    book = folder / "masks.json"
    pictures = {Path(row["file"]).name for row in json.loads(book.read_text(encoding="utf-8"))["masks"].values() if row.get("file")}
    return [(f"masks/{name}", folder / name) for name in ["masks.json"] + sorted(pictures)]


def tags_of(info):
    return [info["tag"]] + ([info["logos_also"]] if "logos_also" in info else [])


def book(folder, kind):
    """The names in small letters that have one (`kind`: faces or masks). A helmet with a cage needs no picture."""
    file = folder / kind / f"{kind}.json"
    rows = json.loads(file.read_text(encoding="utf-8"))[kind] if file.exists() else {}
    return {name.lower() for name, row in rows.items() if row.get("file") or row.get("photo") or row.get("shape") == "helmet"}


def men(folder, info):
    """Everybody of the teams: {team, name, goalie, slot, att, games, face: has he a face, mask}"""
    teams, key, career = ((folder / n).read_bytes() for n in ("teams.db", "key.db", "career.db"))
    seen, masked = book(folder, "faces"), book(folder, "masks")
    for i, team in enumerate(info["teams"]):
        for slot, at in enumerate(struct.unpack_from("<28i", teams, i * 0x2e8 + 0x4c)):
            if at < 0:
                continue
            a, c, _ = struct.unpack_from("<3i", key, at + 0x24)
            name = " ".join(key[at + o:at + o + 16].split(b"\0")[0].decode("latin1") for o in (3, 0x13))
            called = {name.lower(), f"{name} ({team['code']})".lower()}
            yield {"team": i, "name": name, "goalie": slot >= 25, "slot": slot, "att": a, "face": bool(called & seen), "mask": bool(called & masked),
                   "games": struct.unpack_from("<h", career, c)[0] if 0 <= c < len(career) - 1 else 0}


def with_logo(folder, info, places=None):
    """The codes of the teams that have a logo of the pack, or of the one that it names"""
    places = places or [folder / "logos"] + [p / "logos" for p in sorted(folder.resolve().parent.iterdir()) if p != folder.resolve()]
    return {name.split("-", 1)[1].split(".")[0].split("-")[0] for name, _ in logos([p for p in places if p.is_dir()], tags_of(info))}


def contents(folder, info, places=None, pictures=True):
    """How much the pack holds, [so many, of so many], for the game's page of the packs (rosters/RosterPacks.gd). A club of the
    original game has that one's logo and jerseys. `pictures`: with the faces and masks"""
    teams, all_men, have = info["teams"], list(men(folder, info)), with_logo(folder, info, places)
    skaters, goalies = ([p for p in all_men if p["goalie"] == g] for g in (False, True))
    return {"logos": [sum(t["code"] in have or "original" in t for t in teams), len(teams)],
            "jerseys": [sum(t["code"] in info.get("kits", {}) or "original" in t for t in teams), len(teams)],
            "statistics": [sum(p["games"] > 0 for p in all_men), len(all_men)],
            "faces": [sum(p["face"] for p in skaters) if pictures else 0, len(skaters)],
            "masks": [sum(p["mask"] for p in goalies) if pictures else 0, len(goalies)]}


def seal(folder, info):
    """What pack.json says of the other files"""
    info["contents"], info["files"] = contents(folder, info), sums(folder)
    return info


def report(folder):
    """What a player would miss: teams without a logo or colors, men without statistics, a starting goalie who is the lesser one, faces"""
    info = json.loads((folder / "pack.json").read_text(encoding="utf-8"))
    teams, att = (folder / "teams.db").read_bytes(), (folder / "att.db").read_bytes()
    own = [t["code"] for t in info["teams"] if "original" not in t]
    have, counts, all_men = with_logo(folder, info), contents(folder, info), list(men(folder, info))
    classic = json.loads((folder / CLASSIC).read_text(encoding="utf-8")) if (folder / CLASSIC).exists() else {}
    backups, bare = [], []
    for i, team in enumerate(info["teams"]):
        nets = {p["slot"]: (sum(att[p["att"] + 1:p["att"] + 8]), p["name"]) for p in all_men if p["team"] == i and p["goalie"]}
        starts = teams[i * 0x2e8 + 0xbc + 36]
        better = max(nets.values(), key=lambda v: v[0], default=None)
        if starts in nets and better and better[0] > nets[starts][0] + 6:
            backups.append(f"{team['code']} {nets[starts][1]} starts, {better[1]} is rated higher")
        missing = sum(not p["face"] for p in all_men if p["team"] == i and not p["goalie"])
        if counts["faces"][0] and missing > 8:
            bare.append(f"{team['code']} {missing}")
    few = lambda codes: f"missing: {' '.join(codes)}" if codes else "all"
    of = lambda part: "%d of %d" % tuple(counts[part])
    print(f"{info['name']} ({folder.name}), version {info.get('version', 0)}, {len(info['teams'])} teams")
    print(f"  files       {'fit what pack.json says' if fits(folder, info) else 'DO NOT FIT: tools/roster-pack.py sum'}")
    print(f"  logos       {few([c for c in own if c not in have])}")
    print(f"  colors      {few([c for c in own if c not in info.get('kits', {})])}")
    print(f"  classic     {'small logos of its own' if classic else 'small logos are made by the game'}")
    print(f"  statistics  {of('statistics')} men")
    print(f"  faces       {of('faces')} skaters" + (f"; most are missing at {', '.join(bare)}" if bare else ""))
    print(f"  masks       {of('masks')} goalies")
    print(f"  goalies     " + (f"look at {'; '.join(backups)}" if backups else "the better one starts"))


def fits(folder, info):
    return info.get("files") == sums(folder) and info.get("contents") == contents(folder, info)


def main(args):
    with_faces = "--faces" in args
    args = [a for a in args if a != "--faces"]
    if len(args) < 2 or args[0] not in ("sum", "check", "report", "zip"):
        sys.exit(__doc__)
    if args[0] == "zip":
        folder, out = find(args[1]), Path(args[2])
        info = json.loads((folder / "pack.json").read_text(encoding="utf-8"))
        if readable(info):
            if not game_checks(folder):
                sys.exit(f"{folder}: the game cannot use it")
            teams = json.loads((folder / "teams.json").read_text(encoding="utf-8"))
            info = {"tag": "", "teams": teams["teams"] if isinstance(teams, dict) else teams, "kits": {}, **info}
        elif info.get("files") != sums(folder):
            sys.exit(f"{folder}: the checksums do not fit (tools/roster-pack.py sum)")
        codes = {team["code"] for team in info["teams"]} | set(info["kits"])
        files = [(name, folder / name) for name in names(folder)]
        tags = tags_of(info)
        places = [Path(args[3])] if len(args) > 3 else [folder / "logos"] + [
            other.parent / "logos" for other in sorted(folder.resolve().parent.glob("*/pack.json"))
            if json.loads(other.read_text()).get("tag") in tags[1:]]
        if readable(info) and places[0].is_dir():       # its logos may also be named after the team only
            files += [("logos/" + path.name, path) for path in sorted(places[0].iterdir()) if path.suffix in (".svg", ".png", ".webp")
                      and path.stem.split("-")[0] in codes and "-chest" not in path.name]
        files += [("logos/" + name, path) for name, path in (logos(places, tags) if tags[0] else [])
                  if len(tags) == 1 or name.split("-", 1)[1].split(".")[0].split("-")[0] in codes]
        # what a team wears on its chest in place of its logo (view/hd/crests.gd)
        files += [("logos/" + path.name, path) for path in sorted(places[0].glob("*-chest*"))
                  if path.name.split("-chest")[0] in codes]
        if with_faces:
            files += faces(folder / "faces")
            files += masks(folder / "masks") if (folder / "masks/masks.json").exists() else []
        elif (folder / "faces/faces.json").exists():
            print("Without its faces: --faces takes them along")
        if readable(info):
            files.insert(0, ("pack.json", folder / "pack.json"))
        else:
            info["contents"] = contents(folder, info, places, with_faces)
            files.insert(0, ("pack.json", text(info).encode()))
        out.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as archive:
            for name, path in files:        # the same files make the same zip
                entry = zipfile.ZipInfo(f"{info['id']}/{name}")
                entry.external_attr = 0o644 << 16
                archive.writestr(entry, path if isinstance(path, bytes) else path.read_bytes(), zipfile.ZIP_DEFLATED, 9)
        print(f"{out}: {len(files)} files, {out.stat().st_size / 1e6:.1f} MB")
        return
    bad = 0
    for folder in map(find, args[1:]):
        if readable(json.loads((folder / "pack.json").read_text(encoding="utf-8"))):
            if args[0] == "sum":
                print(f"{folder}: has readable files, so there is nothing to sum up")
            elif not game_checks(folder):
                bad = 1
            continue
        if args[0] == "report":
            report(folder)
            continue
        info = json.loads((folder / "pack.json").read_text(encoding="utf-8"))
        if args[0] == "sum":
            (folder / "pack.json").write_text(text(seal(folder, info)), encoding="utf-8")
        elif not fits(folder, info):
            print(f"{folder}: pack.json does not fit the pack's files (tools/roster-pack.py sum)", file=sys.stderr)
            bad = 1
    sys.exit(bad)


if __name__ == "__main__":
    main(sys.argv[1:])
