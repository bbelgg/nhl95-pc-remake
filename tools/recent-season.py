#!/usr/bin/env python3
"""Gives a roster pack of today's NHL real statistics and ratings (docs/MAKE-A-SEASON.md#a-season-of-today).

tools/recent-season.py <pack> <year> <hockey databank .zip> [--also <pack>] [--write]

<pack> is the ID of an installed pack, or its folder. <year> is the first year of the last full season: 2025 for 2025-26. Its statistics go on the cards, as the original shows those of the season
before. The ratings follow the season before it, that one, and the one that is being played, the newest the most. As in tools/season-pack.py
they are learned from the player's own copy of the game and the Hockey Databank; hits, blocks, play with a man short and faceoffs count too.
A man of fewer than five games keeps the ratings he has. The goalie of the most games starts, and the best scorers come on for a pulled goalie.

--also gives the same men the same ratings and statistics in another pack, such as the national teams.

Without --write it only tells what it found. The files are kept in tmp/recent-season/, and a second run asks for nothing: take the newest
season's away to get it again.

private/seasons/<id>/recent.json can hold "ratings" {"Connor McDavid": {"speed": 100}}, and "goalies" {"Name": [won, lost, lost in overtime,
shutouts]} for those whose club has no table on Wikipedia.

Statistics: MoneyPuck.com (free for non-commercial use, with credit, and only the files that its data page lists) and Wikipedia."""
import csv, io, json, re, runpy, struct, sys, time, unicodedata, urllib.request, zipfile
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
KEPT = ROOT / "tmp/recent-season"
AGENT = {"User-Agent": "nhl95-recent-season/1.0"}
SUMMARY = "https://moneypuck.com/moneypuck/playerData/seasonSummary/%d/regular/%s.csv"
SHOTS = "https://peter-tanner.com/moneypuck/downloads/shots_%d.zip"
CLUBS = """Anaheim Ducks,Boston Bruins,Buffalo Sabres,Calgary Flames,Carolina Hurricanes,Chicago Blackhawks,Colorado Avalanche,
Columbus Blue Jackets,Dallas Stars,Detroit Red Wings,Edmonton Oilers,Florida Panthers,Los Angeles Kings,Minnesota Wild,Montreal Canadiens,
Nashville Predators,New Jersey Devils,New York Islanders,New York Rangers,Ottawa Senators,Philadelphia Flyers,Pittsburgh Penguins,San Jose Sharks,
Seattle Kraken,St. Louis Blues,Tampa Bay Lightning,Toronto Maple Leafs,Utah Mammoth,Vancouver Canucks,Vegas Golden Knights,Washington Capitals,
Winnipeg Jets""".replace("\n", "").split(",")
# How much a season weighs: the one before, the last full one, the one being played. A goalie's luck needs longer to even out.
WEIGHT = {"skater": (.25, 1., 1.5), "G": (.5, 1., 1.3)}
S = runpy.run_path(str(ROOT / "tools/season-pack.py"), run_name="x")
FIND = runpy.run_path(str(ROOT / "tools/roster-pack.py"), run_name="x")["find"]
TEAM, PLACES, TABLE = S["TEAM"], 0x4c, 0xbc


def whole(row, key):
    return int(float(row.get(key) or 0))


def plain(name):
    """Letters only, without accents"""
    for a, b in (("ø", "o"), ("Ø", "O"), ("ß", "ss"), ("æ", "ae"), ("ł", "l"), ("đ", "d")):
        name = name.replace(a, b)
    return re.sub("[^a-z]", "", unicodedata.normalize("NFD", name).encode("ascii", "ignore").decode().lower())


def bare(name):
    """As MoneyPuck writes it: a letter with an accent is not there at all"""
    return re.sub("[^a-z]", "", "".join(c for c in name if ord(c) < 128).lower())


# ------------------------------------------------------------------------------------------------
# MoneyPuck
# ------------------------------------------------------------------------------------------------

def kept(url, name):
    path = KEPT / name
    if not path.exists():
        KEPT.mkdir(parents=True, exist_ok=True)
        data = urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=300).read()
        path.write_bytes(data)
        time.sleep(3)
    return path


def sheet(year, what):
    return csv.DictReader(io.StringIO(kept(SUMMARY % (year, what), f"{what}-{year}.csv").read_text(encoding="latin-1")))


def season(year):
    """Every man: name, team, position and his statistics"""
    out = []
    for what in ("skaters", "goalies"):
        by = defaultdict(dict)
        for row in sheet(year, what):
            by[row["playerId"]][row["situation"]] = row
        for number, s in by.items():
            a, five = s["all"], s.get("5on5", {})
            if what == "goalies":
                stats = dict(GP=whole(a, "games_played"), Min=round(float(a["icetime"]) / 60), GA=whole(a, "goals"), SA=whole(a, "ongoal"), worth=float(a["xGoals"]))
            else:
                of = lambda when, key: whole(s.get(when, {}), key)
                stats = dict(GP=whole(a, "games_played"), G=whole(a, "I_F_goals"), A=whole(a, "I_F_primaryAssists") + whole(a, "I_F_secondaryAssists"),
                    SOG=whole(a, "I_F_shotsOnGoal"), PIM=whole(a, "I_F_penalityMinutes"), PPG=of("5on4", "I_F_goals"), SHG=of("4on5", "I_F_goals"),
                    hits=whole(a, "I_F_hits"), won=whole(a, "I_F_faceOffsWon"), lost=whole(a, "faceoffsLost"), blocks=whole(a, "shotsBlockedByPlayer"),
                    take=whole(a, "I_F_takeaways"), ice=float(a["icetime"]) / 60, short=float(s.get("4on5", {}).get("icetime") or 0) / 60,
                    against=float(five.get("OnIce_A_xGoals") or 0), even=float(five.get("icetime") or 0) / 60)
                stats["+/-"] = sum(of(w, "OnIce_F_goals") - of(w, "OnIce_A_goals") for w in ("5on5", "other")) + of("4on5", "OnIce_F_goals") - of("5on4", "OnIce_A_goals")
            out.append(dict(id=str(int(float(number))), name=a["name"], team=a["team"], pos=a["position"], goalie=what == "goalies", stats=stats))
    return out


def special(year):
    """{player: [goals with a man more, with a man less, shots, the same in the play-offs]}, from every shot. The season's file has no goals of 5 on 3."""
    out = defaultdict(lambda: [0] * 6)
    with zipfile.ZipFile(kept(SHOTS % year, f"shots-{year}.zip")) as z, z.open(z.namelist()[0]) as f:
        for r in csv.DictReader(io.TextIOWrapper(f, "latin-1")):
            goal = whole(r, "goal")
            if not r["shooterPlayerId"] or not (goal or whole(r, "shotWasOnGoal")):
                continue
            man, at = out[str(whole(r, "shooterPlayerId"))], 3 * whole(r, "isPlayoffGame")
            man[at + 2] += 1
            if goal:
                sides = [whole(r, side + "SkatersOnIce") - whole(r, side + "EmptyNet") for side in ("home", "away")]     # the sixth skater for a goalie is no man more
                mine, his = sides if r["team"] in ("HOME", r.get("homeTeamCode")) else sides[::-1]
                man[at] += mine > his
                man[at + 1] += mine < his
    return out


# ------------------------------------------------------------------------------------------------
# Wikipedia
# ------------------------------------------------------------------------------------------------

COLUMNS = {"pts": "P", "+/-": "+/-", "toi": "Min", "min": "Min", "ot": "T/OL", "otl": "T/OL", "so": "SHO"}


def text(cell):
    cell = re.sub(r"<sup>.*?</sup>", "", cell, flags=re.S)
    cell = re.sub(r"\{\{sortname\|([^|}]*)\|([^|}]*)[^}]*\}\}", r"\1 \2", cell, flags=re.I)
    cell = re.sub(r"\{\{(?:sort|hs|nts)\|(?:[^|}]*\|)?([^}]*)\}\}", r"\1", cell, flags=re.I)
    cell = re.sub(r"\{\{(?:abbr|tooltip|abbrlink)\|([^|}]*)[^}]*\}\}", r"\1", cell, flags=re.I)
    cell = re.sub(r"\{\{[^{}]*\}\}", "", cell)
    cell = re.sub(r"\[\[(?:[^|\]]*\|)?([^\]]*)\]\]", r"\1", cell)
    if re.match(r'^\s*(?:[\w-]+\s*=\s*(?:"[^"]*"|\S+)\s*)+\|(?!\|)', cell):
        cell = cell.split("|", 1)[1]
    return re.sub(r"'''?|<[^>]*>|&nbsp;|[†‡*#^]", " ", cell).replace("−", "-").replace("–", "-").strip()


def cells(row):
    lines = [line for line in row.split("\n") if line and line[0] in "|!" and line[:2] not in ("|+", "|}", "|-")]
    return [text(c) for line in lines for c in re.split(r"\|\||!!", line[1:])]


def count(value):
    value = value.replace(",", "").replace("+", "").split(":")[0].strip()
    return int(float(value)) if re.fullmatch(r"-?\d*\.?\d+", value) else None


def clubs(year):
    """{(goalie, name): {"": the season, "Post": the play-offs}}, all his clubs together"""
    titles = [f"{year}–{(year + 1) % 100:02d} {c} season" for c in CLUBS]
    pages = {t: page for t, page in CHECK_KEPT(f"clubs-{year}.json", titles).items() if t in titles}
    men = {}
    for title, page in pages.items():
        page = re.sub(r"<ref[^>/]*/>|<ref.*?</ref>|<!--.*?-->", "", page, flags=re.S)
        for m in re.finditer(r"\n(?:\{\||\{\{[^\n]*\n\{\|)(.*?)\n\|\}", page, flags=re.S):
            caption = (re.search(r"\n\|\+(.*)", m[1]) or ["", ""])[1].split("|")[-1]
            heading = ([""] + re.findall(r"\n=+([^=\n]+)=+", page[:m.start()]))[-1]
            part = "Post" if "layoff" in caption or ("eason" not in caption and "layoff" in heading) else ""
            head = None
            for row in re.split(r"\n\|-[^\n]*", m[1]):
                c = cells(row)
                if head is None:
                    keys = [COLUMNS.get(x.lower().replace(" ", ""), x.upper()) for x in c]
                    if "GP" in keys and ("P" in keys and "+/-" in keys or "GA" in keys and ("SA" in keys or "SV%" in keys)):
                        head, goalie = keys, "GA" in keys
                    continue
                name = next((x for x in c[:head.index("GP")] if re.search("[a-z]", x)), "") if len(c) >= len(head) - 1 else ""
                line = {k: count(x) for k, x in zip(head, c)}
                if not name or "total" in name.lower() or line.get("GP") is None:
                    continue
                if "," in name:
                    name = " ".join(x.strip() for x in reversed(name.split(",", 1)))
                man = men.setdefault((goalie, plain(name)), {"": defaultdict(int), "Post": defaultdict(int), "clubs": set()})
                if (title, part) in man["clubs"]:       # two men of one name, or a mistake on the page: the first
                    continue
                man["clubs"].add((title, part))
                for k, v in line.items():
                    man[part][k] += v or 0
    return men


CHECK_KEPT = runpy.run_path(str(ROOT / "tools/season-check.py"), run_name="x")["kept"]


# ------------------------------------------------------------------------------------------------
# the pack
# ------------------------------------------------------------------------------------------------

def roster(folder, teams):
    t, k, a = ((folder / n).read_bytes() for n in ("teams.db", "key.db", "att.db"))
    men = []
    for i in range(len(teams)):
        for slot in range(28):
            at = struct.unpack_from("<i", t, i * TEAM + PLACES + slot * 4)[0]
            if at < 0:
                continue
            att, career, _ = struct.unpack_from("<3i", k, at + 0x24)
            pos = chr(k[at + 2])
            kind = "G" if slot >= 25 else "D" if pos == "D" else "F"
            first, last = S["text_at"](k, at + 3, 16), S["text_at"](k, at + 0x13, 16)
            men.append(dict(first=first, last=last, name=f"{first} {last}", team=teams[i]["code"], no=k[at + 1], pos=pos, kind=kind, slot=slot, att=att, career=career,
                            had=list(a[att:att + (16 if kind == "G" else 20)]), of={}, inches=None, pounds=None, age=None))
    return men


def match(men, year, rows):
    inside = lambda a, b: (lambda rest: all(x in rest for x in a))(iter(b))
    for p in men:
        same = [r for r in rows if r["goalie"] == (p["kind"] == "G")]
        last = lambda r: bare(r["name"].split(" ", 1)[-1]) == bare(p["last"]) and r["name"][0] == p["first"][0]
        found = [r for r in same if bare(r["name"]) == bare(p["name"]) or plain(r["name"]) == plain(p["name"])] \
            or [r for r in same if last(r) and (bare(r["name"])[:3] == bare(p["name"])[:3] or r["team"] == p["team"])] \
            or [r for r in same if r["team"] == p["team"] and 0 < len(plain(p["name"])) - len(bare(r["name"])) < 4 and inside(bare(r["name"]), plain(p["name"]))]
        for rule in (lambda r: (r["pos"] == "D") == (p["kind"] == "D"), lambda r: r["team"] == p["team"]):
            if len(found) > 1:
                found = [r for r in found if rule(r)] or found
        if len(found) == 1:
            p["of"][year] = found[0]
        elif found:
            print(f"{p['name']} ({p['team']}): more than one man of that name in {year}")


def rate(men, years, bank):
    """New ratings as p["r"]"""
    original = S["Original"]()
    scout = S["Scout"](S["Databank"](bank), original)
    teams = defaultdict(lambda: defaultdict(float))
    for y, w in zip(years, WEIGHT["G"]):
        for r in sheet(y, "teams"):
            if r["situation"] == "all":
                for key, of in (("G", "games_played"), ("GF", "goalsFor"), ("GA", "goalsAgainst")):
                    teams[r["team"]][key] += w * whole(r, of)
    goalies = [r["stats"] for y in years for r in MONEY[y] if r["goalie"]]
    league = sum(s["GA"] for s in goalies) / sum(s["SA"] for s in goalies)
    for p in men:
        total = p["all"] = defaultdict(float)
        for y, r in p["of"].items():
            for k, v in r["stats"].items():
                total[k] += WEIGHT["G" if p["kind"] == "G" else "skater"][years.index(y)] * v
        p["stats"] = defaultdict(lambda: None, total)
        if total["SA"]:         # half of it against what the shots were worth, as a good team makes its goalie look good
            p["stats"]["GA"] = (total["GA"] + (total["GA"] + 40) / (total["worth"] + 40) * league * total["SA"]) / 2
    use = [p for p in men if p["all"]["GP"] >= 5]
    for p in men:
        p["r"] = dict(enumerate(p["had"]))
    kept_ratings = [p["r"] for p in use]
    scout.rate(use, teams)
    stand = S["standing"]

    def put(group, byte, scores, kind, which=lambda pos: True):
        sample = [m["r"][byte] for (k, _), m in original.men.items() if k == kind and which(m["pos"])]
        for p, v in zip(group, S["like"](scores, sample)):
            p["r"][byte] = v
    for kind in "FD":
        group = [p for p in use if p["kind"] == kind]
        def of(key, per="ice", few=300):        # drawn towards the mean for a man who played little
            mean = sum(p["all"][key] for p in group) / sum(p["all"][per] for p in group)
            return stand([(p["all"][key] + mean * few) / (p["all"][per] + few) for p in group])
        hits, minutes = of("hits"), of("PIM")
        put(group, 5, [.8 * h + .2 * m for h, m in zip(hits, minutes)], kind)
        put(group, 12, [.5 * h + .5 * m for h, m in zip(hits, minutes)], kind)
        parts = zip(stand([p["r"][11] for p in group]), of("blocks"), of("short", "GP", 20), of("against", "even"), of("+/-", "GP", 30), of("take"))
        put(group, 11, [a + .5 * b + c + .8 * (1 - d) + .5 * e + .4 * f for a, b, c, d, e, f in parts], kind)
    drawn = lambda p: (p["all"]["won"] + 100) / (p["all"]["won"] + p["all"]["lost"] + 200)
    centres, wings = ([p for p in use if p["kind"] == "F" and (p["pos"] == "C") == c] for c in (True, False))
    put(centres, 19, [drawn(p) for p in centres], "F", lambda pos: pos == "C")
    put(wings, 19, [drawn(p) + min(200, p["all"]["won"] + p["all"]["lost"]) / 2000 for p in wings], "F", lambda pos: pos != "C")
    for p, before in zip(use, kept_ratings):        # his weight is known, and not every byte is learned
        p["r"] = {**before, **p["r"], (8 if p["kind"] == "G" else 3): before[8 if p["kind"] == "G" else 3]}


def cards(men, year, told):
    """The statistics of the last full season as p["card"]"""
    pages, extra, left = clubs(year), special(year), []
    for p in men:
        goalie, card = p["kind"] == "G", defaultdict(int)
        mine = p["of"].get(year)
        st = mine["stats"] if mine else None
        found = [v for (g, n), v in pages.items() if g == goalie and n == plain(p["name"])]
        if not found and st:
            found = [v for (g, n), v in pages.items() if g == goalie and n.endswith(plain(p["last"])) and v[""]["GP"] == st["GP"]
                     and (v[""]["GA"] == st["GA"] if goalie else (v[""]["G"], v[""]["A"]) == (st["G"], st["A"]))]
        page = found[0] if len(found) == 1 and p["name"] not in told else None
        if st:
            card.update({k: int(st[k]) for k in (("GP", "Min", "GA", "SA") if goalie else ("GP", "G", "A", "SOG", "PIM", "+/-"))})
            sure = page and (abs(page[""]["GP"] - st["GP"]) < 2 if goalie else all(page[""][k] == st[k] for k in ("GP", "G", "A")))
            if not goalie:
                s = extra[mine["id"]]
                card.update({"PPG": s[0], "SHG": s[1], "PostPPG": s[3], "PostSHG": s[4], "PostSOG": s[5]})
            if sure:
                card.update({k: page[""][k] for k in (("GP", "W", "L", "T/OL", "SHO", "GA", "SA") if goalie else ("PIM", "+/-")) if k in page[""]})
            elif p["name"] in told:
                card.update(zip(("W", "L", "T/OL", "SHO"), told[p["name"]]))
            else:
                left.append((st["GP"], p["name"], p["team"]))
        if page:
            card.update({"Post" + k: page["Post"][k] for k in (("GP", "W", "L", "SHO", "Min", "GA", "SA") if goalie else ("GP", "G", "A", "PIM", "+/-"))})
        p["card"] = card
    return sorted(left, reverse=True)


MONEY = {}


def put(folder, men):
    """p["r"] and p["card"] into the pack"""
    att, career = (bytearray((folder / n).read_bytes()) for n in ("att.db", "career.db"))
    for p in men:
        size = len(p["had"])
        att[p["att"]:p["att"] + size] = bytes(p["r"][b] for b in range(size))
        line = S["career"](dict(kind=p["kind"], stats=p["card"]))
        career[p["career"]:p["career"] + len(line)] = line
    (folder / "att.db").write_bytes(att)
    (folder / "career.db").write_bytes(career)


def done(folder, info):
    tool = runpy.run_path(str(ROOT / "tools/roster-pack.py"), run_name="x")
    new = tool["sums"](folder)
    if info.get("files") != new:
        info["version"] = info.get("version", 0) + 1
        (folder / "pack.json").write_text(tool["text"](tool["seal"](folder, info)), encoding="utf-8")
    print(f"{folder}: version {info['version']}")


def same(men, others):
    """Those of `others` who are in `men` too, with the same values. Two of one name: the one with his number, else nobody."""
    known, found = defaultdict(list), []
    for p in men:
        known[p["kind"], plain(p["name"])].append(p)
    for q in others:
        of = known[q["kind"], plain(q["name"])]
        of = [p for p in of if p["no"] == q["no"]] if len(of) > 1 else of
        if len(of) == 1:
            found.append({**q, "r": of[0]["r"], "card": of[0]["card"]})
    return found


def main():
    args, also = [a for a in sys.argv[1:] if a != "--write"], None
    if "--also" in args and args.index("--also") + 1 < len(args):
        at = args.index("--also")
        also = FIND(args[at + 1])
        del args[at:at + 2]
    if len(args) != 3 or not args[1].isdigit():
        sys.exit(__doc__)
    if not Path(args[2]).exists():
        sys.exit(f"{args[2]} is not there. Where it comes from: docs/MAKE-A-SEASON.md")
    folder, year, bank = FIND(args[0]), int(args[1]), Path(args[2])
    info = json.loads((folder / "pack.json").read_text(encoding="utf-8"))
    notes = ROOT / "private/seasons" / info["id"] / "recent.json"
    told = json.loads(notes.read_text(encoding="utf-8")) if notes.exists() else {}
    years, men = (year - 1, year, year + 1), roster(folder, info["teams"])
    for y in years:
        MONEY[y] = season(y)
        match(men, y, MONEY[y])
    rate(men, years, bank)
    S["given"](men, told.get("ratings", {}))
    left = cards(men, year, told.get("goalies", {}))
    print("no game in these seasons: " + ", ".join(f"{p['name']} ({p['team']})" for p in men if not p["of"]))
    print("at another club now: " + ", ".join(f"{p['name']} ({p['team']}, now {p['of'][year + 1]['team']})" for p in men if year + 1 in p["of"] and p["of"][year + 1]["team"] != p["team"]))
    print("+/- by our own count, and wins unknown, as Wikipedia has no line or another one: " + ", ".join(f"{n} ({t}, {g:.0f} games)" for g, n, t in left))
    overall, card = S["overall"], lambda v: round((v + 5) * 5)
    for kind in "FDG":
        print(kind, ", ".join(f"{p['last']} {card(overall(p))}" for p in sorted((p for p in men if p["kind"] == kind), key=overall, reverse=True)[:20]))
    if "--write" not in sys.argv:
        return
    for p in men:
        p["games"] = sum(w * p["of"][y]["stats"]["GP"] for y, w in ((year, .6), (year + 1, 1.3)) if y in p["of"])
    put(folder, men)
    teams = bytearray((folder / "teams.db").read_bytes())
    for i, team in enumerate(info["teams"]):
        at, mine = i * TEAM + TABLE, {p["slot"]: p for p in men if p["team"] == team["code"]}
        nets = sorted((p for p in mine.values() if p["kind"] == "G"), key=lambda p: p["games"], reverse=True)
        teams[at + 36:at + 38] = bytes(p["slot"] for p in nets[:2])
        points = lambda slot: mine[slot]["all"]["G"] + mine[slot]["all"]["A"]
        teams[at + 38:at + 40] = bytes(max(teams[at + line:at + line + 3], key=points) for line in (3, 0))
    (folder / "teams.db").write_bytes(teams)
    done(folder, info)
    if also:
        there = json.loads((also / "pack.json").read_text(encoding="utf-8"))
        both = same(men, roster(also, there["teams"]))
        put(also, both)
        teams = bytearray((also / "teams.db").read_bytes())
        mine = roster(also, there["teams"])
        for i, team in enumerate(there["teams"]):       # of a national team the best two play, where all are known
            nets = [p for p in both if p["team"] == team["code"] and p["kind"] == "G"]
            if len(nets) > 1 and len(nets) == sum(p["team"] == team["code"] and p["kind"] == "G" for p in mine):
                best = sorted(nets, key=S["overall"], reverse=True)[:2]
                teams[i * TEAM + TABLE + 36:i * TEAM + TABLE + 38] = bytes(p["slot"] for p in best)
                print(f"{team['code']}: " + ", then ".join(p["name"] for p in best))
        (also / "teams.db").write_bytes(teams)
        print(f"{len(both)} men are in {also.name} too")
        done(also, there)


if __name__ == "__main__":
    main()
