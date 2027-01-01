#!/usr/bin/env python3
"""The jersey colors of a roster pack (docs/GET-MORE.md#team-colors): of the HD graphics and the classic ones, together.

tools/team-colors.py show <pack> [CODE]...           what each team wears, in words
tools/team-colors.py set <pack> <colors.json>        changes it. Only what stands in the file, the rest stays
tools/team-colors.py set <pack> CODE home helmet=white socks=dc192f        the same for one jersey, without a file
tools/team-colors.py picture <pack> <out.png>        a picture of every team, home and road (needs the HD graphics and a screen).
                                                     "original" in place of the pack: the teams of 1994-95

<pack> is the ID of an installed pack, or its folder. A file looks like this; a color is a name below or six hex digits:
{"ASS": {"stripe": "EDGED", "home": {"helmet": "white"}, "road": {"shoulders": "red", "socks": "f8fafc"}}}
A jersey can also be the whole list of eight, in the order body, shoulders, sleeves, stripe, second, helmet, pants, socks.

Nothing is written unless all of it is right. The pack gets its next version and new checksums. The colors of the club's small classic
crest stay. A pack that is made from private/seasons/<id>/ gets them there too, so that they stay when it is made again."""
import json, re, runpy, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PARTS = ["body", "shoulders", "sleeves", "stripe", "second", "helmet", "pants", "socks"]
NAMES = {"white": "f8fafc", "black": "23252c", "red": "dc192f", "blue": "164898", "navy": "132953", "gold": "ffb924"}
SIDES = {"home": "homepals.bin", "road": "awaypals.bin"}
STYLES = (ROOT / "view/hd/styles.gd").read_text(encoding="utf-8")
CHOICES = {key: re.search(r"enum %s \{([^}]*)\}" % enum, STYLES)[1].replace(" ", "").split(",") for key, enum in (("stripe", "Stripe"), ("pads", "Pad"))}
tool = lambda name: runpy.run_path(str(ROOT / "tools" / name), run_name="x")


find = tool("roster-pack.py")["find"]


def color(value, where, wrong):
    value = str(value).lower().lstrip("#")
    value = NAMES.get(value, value)
    if not re.fullmatch("[0-9a-f]{6}", value):
        wrong.append(f"{where}: {value} is no color. Six hex digits, or {', '.join(NAMES)}")
    return value


def changed(kit, told, code, wrong):
    """The kit with what is told of it. What is not right goes into `wrong`."""
    kit = {**kit}
    for key, value in told.items():
        if key == "away":
            key = "road"
        where = f"{code} {key}"
        if key in CHOICES:
            if value not in CHOICES[key]:
                wrong.append(f"{where}: {value}. It is one of {', '.join(CHOICES[key])}")
            kit[key] = value
        elif key in ("leather", "gloves"):
            kit[key] = color(value, where, wrong)
        elif key not in SIDES:
            wrong.append(f"{where}: not known. It is stripe, pads, leather, gloves, home or road")
        elif isinstance(value, list):
            if len(value) != 8:
                wrong.append(f"{where}: {len(value)} colors, not 8: {', '.join(PARTS)}")
            kit[key] = [color(v, where, wrong) for v in value]
        else:
            row = list(kit.get(key, []))
            if not row and set(value) != set(PARTS):
                wrong.append(f"{where}: the team has no colors yet, so it needs all of {', '.join(PARTS)}")
                continue
            row = row or [""] * 8
            for part, v in value.items():
                if part not in PARTS:
                    wrong.append(f"{where}: {part} is not one of {', '.join(PARTS)}")
                else:
                    row[PARTS.index(part)] = color(v, f"{where} {part}", wrong)
            kit[key] = row
    for key in ("home", "road"):
        if key not in kit:
            wrong.append(f"{code}: no {key} jersey")
    return {"stripe": "EDGED", "pads": "RAILS", "leather": "ece7dc", **kit}


def change(folder, told):
    """Returns the codes that changed. Stops with every mistake at once, before anything is written."""
    info, wrong = json.loads((folder / "pack.json").read_text(encoding="utf-8")), []
    kits, codes = info.setdefault("kits", {}), [t["code"] for t in info["teams"]]
    new = {}
    for code, what in told.items():
        if code not in codes and code not in kits:
            wrong.append(f"{code} is no team of this pack: {' '.join(codes)}")
            continue
        kit = changed(kits.get(code, {}), what, code, wrong)
        if kit != kits.get(code):
            new[code] = kit
    if wrong:
        sys.exit("Nothing was changed:\n  " + "\n  ".join(wrong))
    if not new:
        return []
    kits.update(new)
    season, packs = tool("season-pack.py"), tool("roster-pack.py")
    size, own = season["PALETTE"], [t["code"] for t in info["teams"] if "original" not in t]     # the others have the original's
    for side, name in SIDES.items():
        data = bytearray((folder / name).read_bytes())
        for code in set(new) & set(own):
            at = own.index(code) * size
            data[at:at + size] = season["palette"](new[code][side], data[at:at + size])
        (folder / name).write_bytes(data)
    info["version"] = info.get("version", 0) + 1
    (folder / "pack.json").write_text(packs["text"](packs["seal"](folder, info)), encoding="utf-8")
    made_from(info["id"], new)
    return list(new)


def made_from(pack, new):
    source = ROOT / "private/seasons" / pack
    if not (source / "kits.json").exists() or not (source / "season.json").exists():
        return
    kits = json.loads((source / "kits.json").read_text(encoding="utf-8"))
    for team in json.loads((source / "season.json").read_text(encoding="utf-8"))["teams"]:
        if team["code"] in new:
            kits[team["data"]] = new[team["code"]]
    (source / "kits.json").write_text(json.dumps(kits, indent=1) + "\n", encoding="utf-8")


def show(folder, codes):
    info, words = json.loads((folder / "pack.json").read_text(encoding="utf-8")), {v: k for k, v in NAMES.items()}
    for team in info["teams"]:
        kit = info.get("kits", {}).get(team["code"])
        if codes and team["code"] not in codes:
            continue
        print(team["code"], f"{kit['stripe']}, pads {kit['pads']} {kit['leather']}" if kit else "as in 1994-95")
        for side in SIDES if kit else []:
            print(f"  {side}  " + "  ".join(f"{part} {words.get(c, c)}" for part, c in zip(PARTS, kit[side])))


def main(args):
    if len(args) < 2 or args[0] not in ("show", "set", "picture") or args[0] != "show" and len(args) < 3:
        sys.exit(__doc__)
    folder = Path("original") if args[:2] == ["picture", "original"] else find(args[1])
    if args[0] == "show":
        show(folder, args[2:])
    elif args[0] == "picture":
        godot = subprocess.run([ROOT / "tools/find-godot.sh"], capture_output=True, text=True, check=True).stdout.strip()
        sys.exit(subprocess.run([godot, "--path", ROOT, "--disable-vsync", "--script", "tools/kit-sheet.gd", "--", folder if str(folder) == "original" else folder.resolve(), Path(args[2]).resolve()]).returncode)
    else:
        if len(args) == 3:
            try:
                told = json.loads(Path(args[2]).read_text(encoding="utf-8"))
            except (OSError, ValueError) as e:
                sys.exit(f"{args[2]}: {e}")
        else:
            if len(args) < 5 or any("=" not in a for a in args[4:]):
                sys.exit(__doc__)
            told = {args[2]: {args[3]: dict(a.split("=", 1) for a in args[4:])}}
        done = change(folder, told)
        print(f"{folder.name}: changed {', '.join(done)}" if done else f"{folder.name}: they wear that already")


if __name__ == "__main__":
    main(sys.argv[1:])
