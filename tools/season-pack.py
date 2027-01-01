#!/usr/bin/env python3
"""Makes the roster pack (docs/PACKS.md) of a real NHL season from its statistics (docs/SEASON-PACKS-PLAN.md).

tools/season-pack.py start <season folder> <hockey databank .zip> <year>    the files to fill in, for the season that began then
tools/season-pack.py <season folder> <hockey databank .zip> <packs folder> [--report]

The season folder has season.json (year, id, name, tag, and per team the Databank's code, ours and whether it is a
club that looks the same in the original game; maybe "moves", {"First Last": club}, for a traded man who is wanted at
another club than the one of his most games; "lines" and "ratings", see ORDERS and given), numbers.csv (jersey numbers), kits.json (HD kits) and maybe logos/. The ratings are
learned each time from the player's own copy of the game: how its ratings of NHL 94-95 follow the statistics of 1993-94.
Nothing of them is kept here. --report prints how good that is and the best players."""
import bisect, csv, io, itertools, json, re, runpy, shutil, struct, sys, unicodedata, zipfile
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ORIGINAL = ROOT / "assets/original_gamefiles"
TEAM, KEY, PALETTE = 0x2e8, 0x34, 0x1c0
LEARN = 1993                        # the season behind the ratings of NHL 94-95
MEN = {"F": 14, "D": 7, "G": 2}     # of each team, those with the most games
# the Databank's code of a club -> that of view/hd/styles.gd, where they differ
OURS = {"CAL": "CGY", "FLO": "FLA", "HAR": "HFD", "LAK": "LA", "NJD": "NJ", "SJS": "SJ", "TBL": "TB", "WAS": "WSH", "WIN": "WPG"}
UNSET = 100                         # an empty place of the line table
DIVISION = {"SM": 0, "NO": 1, "AD": 2, "PT": 3, "PC": 0, "CE": 1, "NE": 2, "AT": 3}     # Pacific, Central, Northeast, Atlantic in the original
# How much a team's goal difference moves its players, in standard deviations: so much that team levels follow the
# points as closely as in the original (--report).
TABLE = 0.1

# bytes of ATT.DB that are learned
SKATER = {1: "speed", 2: "agility", 4: "shot power", 5: "checking", 6: "stick handling", 7: "accuracy", 9: "passing",
          10: "offense", 11: "defense", 12: "aggressive", 13: "endurance", 14: "shoot/pass", 15: "injury", 19: "faceoffs"}
GOALIE = {1: "glove left", 2: "glove right", 3: "stick left", 4: "stick right", 5: "puck control", 6: "speed",
          7: "agility", 10: "offense", 11: "defense"}
CORE = {"F": (1, 2, 4, 6, 7, 9, 10, 11), "D": (1, 2, 4, 5, 6, 9, 10, 11), "G": (1, 2, 3, 4, 7, 10, 11)}


def plain(name):
    return re.sub("[^a-z]", "", unicodedata.normalize("NFD", name).encode("ascii", "ignore").decode().lower())


def number(text):
    return int(float(text)) if text not in ("", None) else None


# ------------------------------------------------------------------------------------------------
# the statistics
# ------------------------------------------------------------------------------------------------

class Databank:
    def __init__(self, path):
        with zipfile.ZipFile(path) as z:
            for name in ("Master", "Scoring", "Goalies", "Teams"):
                text = z.read(name + ".csv").decode("utf-8", "replace")
                setattr(self, name.lower(), list(csv.DictReader(io.StringIO(text, newline=""))))
        self.master = {r["playerID"]: r for r in self.master if r["playerID"]}

    def season(self, year):
        """The teams by code, and every man once: his numbers of all his teams together, his team that of the most games."""
        here = lambda rows: [r for r in rows if r["year"] == str(year) and r["lgID"] == "NHL"]
        teams = {r["tmID"]: r for r in here(self.teams)}
        men = {}
        for goalie, rows in ((False, here(self.scoring)), (True, here(self.goalies))):
            for r in rows:
                if not number(r["GP"]) or (not goalie and r["pos"] == "G"):
                    continue
                m = self.master[r["playerID"]]
                stats = {k: number(v) for k, v in r.items() if k not in ("playerID", "year", "tmID", "lgID", "pos", "stint")}
                p = men.get((goalie, r["playerID"]))
                if p is None:
                    hand = m["shootCatch"] or "L"
                    pos = "G" if goalie else (r["pos"] or m["pos"] or "C")[0]
                    pos = {"W": "R" if hand == "R" else "L", "F": "C"}.get(pos, pos)
                    p = men[goalie, r["playerID"]] = dict(first=m["firstName"], last=m["lastName"], pos=pos, hand=hand,
                        kind="G" if goalie else "D" if pos == "D" else "F", inches=number(m["height"]), pounds=number(m["weight"]),
                        age=year - int(m["birthYear"]) if m["birthYear"] else None, most=0, clubs=set(), stats=defaultdict(lambda: None))
                p["clubs"].add(r["tmID"])
                if stats["GP"] > p["most"]:
                    p["most"], p["team"] = stats["GP"], r["tmID"]
                for k, v in stats.items():
                    if v is not None:
                        p["stats"][k] = (p["stats"][k] or 0) + v
        return teams, list(men.values())


# ------------------------------------------------------------------------------------------------
# the ratings
# ------------------------------------------------------------------------------------------------

def standing(values):
    """Each value's place among them, 0 to 1. What is not known is in the middle."""
    known = sorted(v for v in values if v is not None)
    return [.5 if v is None else (bisect.bisect_left(known, v) + bisect.bisect_right(known, v)) / 2 / len(known) for v in values]


def features(men, teams, goalies):
    S = lambda key: [p["stats"][key] for p in men]
    games = S("GP")
    top = max(games)
    def rate(key, few=20):       # a game, drawn towards the mean for a man of few games
        got = S(key)
        mean = sum(v or 0 for v in got) / sum(games)
        return [None if v is None else (v + mean * few) / (g + few) for v, g in zip(got, games)]
    columns = [[min(g, .7 * top) for g in games]]
    if goalies:
        columns += [[(sa - ga + 528) / (sa + 600) if sa and ga is not None else None for sa, ga in zip(S("SA"), S("GA"))],
                    [-(ga + 70) / ((m or g * 60) / 60 + 20) if ga is not None else None for ga, m, g in zip(S("GA"), S("Min"), games)],
                    [(so or 0) / g for so, g in zip(S("SHO"), games)]]
    else:
        columns += [rate(k) for k in ("G", "A", "SOG", "PIM", "+/-", "PPG", "SHG")]
        columns += [[(g + 3) / (s + 30) if s is not None else None for g, s in zip(S("G"), S("SOG"))]]
    a_game = lambda p, key: number(teams[p["team"]][key]) / number(teams[p["team"]]["G"])
    columns += [[p["inches"] for p in men], [p["pounds"] for p in men], [p["age"] for p in men],
                [-a_game(p, "GA") for p in men], [a_game(p, "GF") for p in men]]
    columns = [standing(c) for c in columns]
    return [[1.] + [c[i] for c in columns] + [columns[1][i] ** 4, columns[2][i] ** 4] for i in range(len(men))]


def fit(X, Y, ease=1.):
    """Ridge regression by elimination."""
    n = len(X[0])
    M = [[sum(x[i] * x[j] for x in X) + (ease if i == j and i else 0) for j in range(n)] + [sum(x[i] * y for x, y in zip(X, Y))]
         for i in range(n)]
    for i in range(n):
        p = max(range(i, n), key=lambda r: abs(M[r][i]))
        M[i], M[p] = M[p], M[i]
        for r in range(n):
            if r != i:
                q = M[r][i] / M[i][i]
                for c in range(i, n + 1):
                    M[r][c] -= q * M[i][c]
    return [M[i][n] / M[i][i] for i in range(n)]


dot = lambda a, b: sum(x * y for x, y in zip(a, b))


def like(scores, sample):
    """The scores as ratings in the proportions of the sample. Equal scores keep the order of the list."""
    sample = sorted(sample)
    out = [0] * len(scores)
    for k, i in enumerate(sorted(range(len(scores)), key=lambda i: scores[i])):
        out[i] = sample[min(len(sample) - 1, int((k + .5) / len(scores) * len(sample)))]
    return out


def text_at(data, at, size):
    return data[at:at + size].split(b"\0")[0].decode("latin1")


class Original:
    """The players of the game itself, NHL 94-95."""
    def __init__(self):
        read = lambda name: (ORIGINAL / name).read_bytes()
        teams, key, att = read("TEAMS.DB"), read("KEY.DB"), read("ATT.DB")
        self.men, self.lines, self.teams = {}, {}, {}
        for t in range(26):
            code = text_at(teams, t * TEAM, 5)
            self.teams[code] = dict(index=t, city=text_at(teams, t * TEAM + 5, 21), name=text_at(teams, t * TEAM + 0x1a, 13),
                                    factors=teams[t * TEAM + 0x2dc:t * TEAM + 0x2e8])
            for i in range(28):
                k = struct.unpack_from("<i", teams, t * TEAM + 0x4c + i * 4)[0]
                if k < 0:
                    continue
                a = struct.unpack_from("<i", key, k + 0x24)[0]
                pos = chr(key[k + 2])
                kind = "G" if i >= 25 else "D" if pos == "D" else "F"
                self.men.setdefault((kind, plain(text_at(key, k + 3, 16) + text_at(key, k + 0x13, 16))),
                                    dict(pos=pos, team=code, r=att[a:a + (16 if kind == "G" else 20)]))
        self.palettes = [read("HOMEPALS.BIN"), read("AWAYPALS.BIN")]


class Scout:
    """Learns the original's ratings from the statistics before them."""
    def __init__(self, bank, original):
        self.original = original
        teams, men = bank.season(LEARN)
        self.weights, self.samples, self.heavy, self.tried = {}, {}, {}, {}
        for kind in "FDG":
            hit = [(p, original.men[kind, plain(p["first"] + p["last"])]) for p in men
                   if p["kind"] == kind and p["stats"]["GP"] >= (1 if kind == "G" else 5) and (kind, plain(p["first"] + p["last"])) in original.men]
            X = features([h[0] for h in hit], teams, kind == "G")
            self.tried[kind] = (hit, X, teams)
            for b in GOALIE if kind == "G" else SKATER:
                for group in ("C", "W") if (kind, b) == ("F", 19) else ("",):    # only centres are measured by faceoffs
                    use = [i for i, h in enumerate(hit) if not group or (h[1]["pos"] == "C") == (group == "C")]
                    Y = [hit[i][1]["r"][b] for i in use]
                    self.weights[kind, b, group] = fit([X[i] for i in use], Y)
                    self.samples[kind, b, group] = Y
            at = 8 if kind == "G" else 3
            known = [h for h in hit if h[0]["pounds"]]
            self.heavy[kind] = fit([[1., h[0]["pounds"]] for h in known], [h[1]["r"][at] for h in known], 0.)

    def rate(self, men, teams, table=TABLE):
        ahead = {t: (number(r["GF"]) - number(r["GA"])) / number(r["G"]) for t, r in teams.items()}
        apart = spread([*ahead.values()])
        for kind in "FDG":
            group_men = [p for p in men if p["kind"] == kind]
            X = features(group_men, teams, kind == "G")
            for p in group_men:
                p["r"] = {8 if kind == "G" else 3: max(0, min(15, round(dot(self.heavy[kind], [1., p["pounds"] or 190]))))}
            for (k, b, group), w in self.weights.items():
                if k != kind:
                    continue
                use = [i for i, p in enumerate(group_men) if not group or (p["pos"] == "C") == (group == "C")]
                push = table * spread([dot(w, X[i]) for i in use]) if b in CORE[kind] else 0
                got = like([dot(w, X[i]) + push * ahead[group_men[i]["team"]] / apart for i in use], self.samples[k, b, group])
                for i, v in zip(use, got):
                    group_men[i]["r"][b] = v


# The bytes of a rating, as the player card calls them. It shows (byte + 5) * 5, so 25 to 100.
CARD = {"speed": 1, "agility": 2, "shot power": 4, "checking": 5, "stick handling": 6, "accuracy": 7, "passing": 9, "offense": 10, "defense": 11,
        "aggressiveness": 12, "endurance": 13, "faceoffs": 19}


def given(men, told):
    """What "ratings" of season.json says of a man, where the statistics cannot know it: {"Peter Bondra": {"speed": 100}}. "overall" moves all
    that count for it together."""
    for name, values in told.items():
        found = [p for p in men if f"{p['first']} {p['last']}" == name]
        if len(found) != 1:
            sys.exit(f"ratings: {name} is in the pack {len(found)} times")
        p, = found
        for what, value in values.items():
            if not (isinstance(value, int) and 25 <= value <= 100 and value % 5 == 0 or what == "overall" and 25 <= value <= 100) or \
                    what != "overall" and (what not in CARD or p["kind"] == "G"):
                sys.exit(f"ratings of {name}: {what} {value}. It is 25 to 100 in fives, of {', '.join(CARD)}; of a goalie only overall")
            if what != "overall":
                p["r"][CARD[what]] = value // 5 - 5
                continue
            core, aim, moved = CORE[p["kind"]], value / 5 - 5, Counter()
            for _ in range(200):        # a step at a time, all in turn, so that he keeps his strong and weak sides
                off = aim - overall(p)
                free = [b for b in core if (p["r"][b] < 15 if off > 0 else p["r"][b] > 0)]
                if abs(off) < .5 / len(core) or not free:
                    break
                b = min(free, key=lambda b: moved[b])
                moved[b] += 1
                p["r"][b] += 1 if off > 0 else -1


def spread(values):
    mean = sum(values) / len(values)
    return (sum((v - mean) ** 2 for v in values) / len(values)) ** .5


def together(a, b):
    ma, mb = sum(a) / len(a), sum(b) / len(b)
    return sum((x - ma) * (y - mb) for x, y in zip(a, b)) / (len(a) * spread(a) * spread(b))


def overall(p, r=None):
    r = r or p["r"]
    return sum(r[b] for b in CORE[p["kind"]]) / len(CORE[p["kind"]])


# ------------------------------------------------------------------------------------------------
# a team's lines
# ------------------------------------------------------------------------------------------------

def points(p):
    return p["stats"]["G"] + p["stats"]["A"]


def worth(p):
    """How early a man is on the ice: his ratings, and how much he played and scored."""
    return overall(p) + 5 * points(p) / (p["stats"]["GP"] + 10) + p["stats"]["GP"] / 40


# What "lines" of season.json can tell of a club, by its code, where the tool guesses wrong: how many rows, and who is in each.
# A place is a man's "First Last". What is not told is still the tool's own.
#   "lines": {"PHI": {"forwards": [["John LeClair", "Eric Lindros", "Mikael Renberg"], ...], "pairs": ...}}
ORDERS = {"forwards": (4, 3), "pairs": (3, 2), "power": (2, 5), "kill": (2, 4)}     # left, centre, right; left, right; both; wing, centre, both


def ordered(told, men, code):
    """The names as men."""
    out = {}
    for what, rows in told.items():
        if what not in ORDERS or [len(row) for row in rows] != [ORDERS[what][1]] * ORDERS[what][0]:
            sys.exit(f"lines of {code}: {what} should be {ORDERS.get(what, list(ORDERS))}, rows and men in each")
        out[what] = []
        for k, row in enumerate(rows):
            found = [[p for p in men if f"{p['first']} {p['last']}" == name] for name in row]
            wrong = [n for n, f in zip(row, found) if len(f) != 1]
            if wrong or len({id(f[0]) for f in found}) != len(row):
                sys.exit(f"lines of {code}: {what} {k + 1}: not in the team, or twice: {', '.join(wrong) or row}")
            out[what].append([f[0] for f in found])
        men_in = [id(p) for row in out[what] for p in row]
        if what in ("forwards", "pairs") and len(set(men_in)) != len(men_in):
            sys.exit(f"lines of {code}: a man is twice in {what}")
    return out


def line_up(men, told={}, code=""):
    """Their places in the roster (0-24 skaters, 25-27 goalies) and the line table of TEAMS.DB."""
    told = ordered(told, men, code)
    forwards = sorted((p for p in men if p["kind"] == "F"), key=worth, reverse=True)
    defense = sorted((p for p in men if p["kind"] == "D"), key=worth, reverse=True)
    goalies = sorted((p for p in men if p["kind"] == "G"), key=lambda p: (p["stats"]["GP"], overall(p)), reverse=True)
    roster = forwards + defense
    at = {id(p): i for i, p in enumerate(roster)}
    # The twelve best dress, but at least three centres. Then each place goes to its best man, and those left over to
    # the side of their hand or to where a place is free.
    dressed = forwards[:12]
    for p in [p for p in forwards[12:] if p["pos"] == "C"]:
        if sum(q["pos"] == "C" for q in dressed) >= 3:
            break
        dressed.remove(next(q for q in reversed(dressed) if q["pos"] != "C"))
        dressed.append(p)
    places = {"L": [], "C": [], "R": []}
    waiting = []
    for p in dressed:
        (places[p["pos"]] if len(places[p["pos"]]) < 4 else waiting).append(p)
    for p in waiting:
        sides = ("RLC" if p["hand"] == "R" else "LRC") if p["pos"] != "L" else "RLC"
        places[next(s for s in sides if len(places[s]) < 4)].append(p)
    for s in places:
        places[s].sort(key=worth, reverse=True)
    lines = [[places[s][i] for s in "LCR"] for i in range(4)]
    if "forwards" in told:
        lines = told["forwards"]
        dressed = sum(lines, [])
    if "pairs" in told:
        defense = sum(told["pairs"], []) + [p for p in defense if all(p is not q for row in told["pairs"] for q in row)]
    def pair(two):               # left and right by the hand
        return two if (two[0]["hand"] == "L", two[1]["hand"] == "R") != (False, False) else two[::-1]
    pairs = told.get("pairs") or [pair(defense[i:i + 2]) for i in (0, 2, 4)]
    side = {id(p): i for line in lines for i, p in enumerate(line)}
    def unit(pool, score, used, count):
        return [p for p in sorted(pool, key=score, reverse=True) if id(p) not in used][:count]
    def advantage(p):
        return ((p["stats"]["PPG"] or 0) * 3 + points(p)) / (p["stats"]["GP"] + 10)
    def killing(p):
        return overall(p, {b: p["r"][11] for b in CORE[p["kind"]]}) + (p["stats"]["SHG"] or 0) * .5 + p["stats"]["GP"] / 60
    power, kill, used, busy = [], [], set(), set()
    for _ in range(2):
        attack = []
        for s in range(3):
            attack += unit([p for p in dressed if side[id(p)] == s], advantage, used, 1)
        back = pair(unit(defense[:6], advantage, used, 2))
        power += attack + back
        used |= {id(p) for p in attack + back}
        centre = unit([p for p in dressed if side[id(p)] == 1], killing, busy, 1)
        wing = unit([p for p in dressed if side[id(p)] != 1], killing, busy, 1)
        back = pair(unit(defense[:6], killing, busy, 2))
        kill += wing + centre + back
        busy |= {id(p) for p in wing + centre + back}
    power = sum(told["power"], []) if "power" in told else power
    kill = sum(told["kill"], []) if "kill" in told else kill
    first, second = max(lines[0], key=points), max(lines[1], key=points)
    left = [p for p in roster if p not in dressed and p not in defense[:6]]
    table = [at[id(p)] for p in sum(lines, []) + sum(pairs, []) + power + kill]
    table += [25, 26] + [at[id(second)], at[id(first)]] + [at[id(p)] for p in left]
    return roster, goalies, table + [UNSET] * (0x30 - len(table))


# ------------------------------------------------------------------------------------------------
# the files
# ------------------------------------------------------------------------------------------------

def words(*values):
    return struct.pack("<%dH" % len(values), *((v or 0) & 0xffff for v in values))


def career(p):
    s = p["stats"]
    half = lambda t: [s[t + k] or 0 for k in ("GP", "G", "A")] + [(s[t + "G"] or 0) + (s[t + "A"] or 0)] + \
        [s[t + k] or 0 for k in ("PPG", "SHG", "PIM", "SOG", "+/-")]
    if p["kind"] != "G":
        return words(*half(""), *half("Post"), 0, 0)
    def net(t):
        minutes, against, shots = s[t + "Min"] or 0, s[t + "GA"] or 0, s[t + "SA"] or 0
        return [s[t + "GP"], s[t + "W"], s[t + "L"], s["T/OL"] if not t else 0, s[t + "SHO"], 0, minutes, against,
                round(against * 6000 / minutes) if minutes else 0, shots, round((shots - against) * 1000 / shots) if shots else 0]
    return words(*net(""), *net("Post"), 0, 0, 0, 0, 0)


def ratings(p):
    r = p["r"]
    if p["kind"] == "G":
        return bytes([int(p["hand"] == "L")] + [r[b] for b in range(1, 9)] + [8, r[10], r[11], 8, 12, 12, 12])
    return bytes([int(p["hand"] == "L")] + [r[b] for b in range(1, 8)] + [8] + [r[b] for b in range(9, 16)] + [8, 8, 8, r[19]])


def cut(text, size):
    return text.encode("latin1", "replace")[:size].ljust(size, b"\0")


def shade(color, factor=1.):
    """RRGGBB in the 0-63 of the game's palettes"""
    return [min(63, round(int(color[i:i + 2], 16) / 4.05 * factor)) for i in (0, 2, 4)]


# Which of the 48 jersey colours of a palette record (from 0x90) is what, as NosewebImport.ROLE_GROUPS: [entry, brightness]
ROLES = {
    "helmet": [[0xbe, .93], [0xbf, 1]], "shoulder": [[0xa1, .93], [0xa3, 1]], "stripe": [[0x96, 1], [0x98, 1], [0xa8, 1], [0xaa, 1], [0xb3, 1]],
    "sleeve": [[0x90, .86], [0x91, .93], [0x92, 1], [0x93, .52], [0x94, .43], [0x95, .35], [0x99, .52], [0x9a, .43], [0x9b, .35],
               [0x9c, 1], [0x9d, .93], [0x9e, .86], [0x9f, 1]],
    "second": [[0x97, 1], [0xa9, 1], [0xbb, 1], [0xbc, 1], [0xbd, 1]],
    "body": [[0xa0, 1], [0xa2, .93], [0xa4, .86], [0xa5, 1], [0xa6, .93], [0xa7, .86], [0xab, .52], [0xac, .43], [0xad, .35], [0xae, 1], [0xaf, .93]],
    "pants": [[0xb0, 1], [0xb1, .35], [0xb2, 1], [0xb4, .45]], "socks": [[0xb5, 1], [0xb6, .93], [0xb7, .86]],
    "sock": [[0xb8, 1], [0xb9, 1], [0xba, 1]]}


# The entries with which the original draws the crest of a club on its scoreboard. The game finds that crest by the club's
# code, so a pack's team that is not one of the original's still shows it: in the palette of the pack.
CREST = {
    "BOS": "c5c6d6e6f5f6", "NYI": "c6d7d9e7e8e9f5f6f7f8f9", "OTT": "d6d7d8e5e6e7e8e9f5f6f7f8f9", "WSH": "f7f9",
    "CGY": "c5c6c7", "CHI": "c5c6cad5d6d8dae5e7e8f5f6f7f8f9", "HFD": "c5c6c7c8c9d8", "LA": "c9d6d7d8e5e8f5f7", "NJ": "c5c6c7c8d5d6",
    "PIT": "c7d6d7e6e7f6f7f8", "STL": "c6c7c8c9", "TOR": "f5f8f9", "VAN": "c5c7c8c9d5d6d7d8d9e6e7e8e9f6f7f8", "WPG": "c9d9e6e7e8e9f7f8f9"}
FREE = range(53, 64)            # the colours of a record that neither ROLES nor the chest take


def crest(record, code, source, change):
    """The colours of the club's crest from the player's own game, `change` {RRGGBB: RRGGBB} for another era's."""
    change = {tuple(shade(a)): tuple(shade(b)) for a, b in change.items()}
    groups = {}
    for entry in bytes.fromhex(CREST[code]):
        at = source[0xc0 + entry] - 0x80
        color = tuple(source[at * 3:at * 3 + 3])
        groups.setdefault(change.get(color, color), []).append(entry)
    apart = lambda pair: sum((a - b) ** 2 for a, b in zip(*pair)) * min(len(groups[c]) for c in pair)
    while len(groups) > len(FREE):
        keep, drop = min(itertools.combinations(groups, 2), key=apart)
        groups[keep] += groups.pop(drop)
    for at, (color, entries) in zip(FREE, groups.items()):
        record[at * 3:at * 3 + 3] = bytes(color)
        for entry in entries:
            record[0xc0 + entry] = 0x80 + at
    return record


def palette(kit, template):
    """The classic colours of an HD kit: body, shoulders, sleeves, stripe, second stripe, helmet, pants, socks"""
    colors = dict(zip(("body", "shoulder", "sleeve", "stripe", "second", "helmet", "pants", "socks"), kit))
    colors["sock"] = colors["stripe"]
    record = bytearray(template)
    for role, entries in ROLES.items():
        for entry, factor in entries:
            at = entry - 0x90
            record[at * 3:at * 3 + 3] = bytes(shade(colors[role], factor))
            record[0xc0 + entry] = 0x80 + at
    for i, factor in enumerate((.93, 1, 1, 1, .93)):             # where the original has a club's crest: plain cloth
        record[(48 + i) * 3:(48 + i) * 3 + 3] = bytes(shade(colors["body"], factor))
        for group in (0xc0, 0xd0, 0xe0, 0xf0):
            record[0xc0 + group + i] = 0x80 + 48 + i
    return record


def chosen(teams, everyone):
    men = []
    for code in teams:
        for kind, count in MEN.items():
            mine = [p for p in everyone if p["team"] == code and p["kind"] == kind]
            men += sorted(mine, key=lambda p: (-p["most"], -p["stats"]["GP"], p["last"], p["first"]))[:count]
    return men


def start(folder, bank_path, year):
    """The files of a season folder, with what is known filled in."""
    if (folder / "season.json").exists():
        sys.exit(f"{folder} has a season already")
    teams, everyone = Databank(bank_path).season(year)
    if not teams:
        sys.exit(f"The databank has no NHL season that began in {year}")
    clubs = json.loads((ROOT / "tools/season-kits.json").read_text())["clubs"]
    rows, kits, bare = [], {}, []
    for data in sorted(teams):
        code = OURS.get(data, data)
        kit = next((k for k in clubs.get(code, {}).get("kits", []) if k["from"] <= year <= k["to"]), None)
        row = {"data": data, "code": code}
        if kit and kit.get("same_as") == code:
            row["original"] = True
        else:
            row["name"] = re.sub(r"( Red| Maple| North| Golden| Blue)? \S+$", "", teams[data]["name"])[:12]
            if kit and "home" in kit:
                kits[data] = {k: v for k, v in kit.items() if k not in ("from", "to")}
            else:
                bare.append(teams[data]["name"])
        rows.append(row)
    short = f"{year % 100:02}{(year + 1) % 100:02}"
    info = {"year": year, "id": "nhl" + short, "name": f"NHL {short[:2]}-{short[2:]}", "version": 1, "tag": "NHL" + short[2:], "short": "NHL" + short[2:], "teams": rows}
    (folder / "logos").mkdir(parents=True, exist_ok=True)
    (folder / "season.json").write_text(json.dumps(info, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    (folder / "kits.json").write_text(json.dumps(kits, indent=1) + "\n")
    men = chosen(teams, everyone)
    with (folder / "numbers.csv").open("w", newline="", encoding="utf-8") as f:
        out = csv.writer(f)
        out.writerow(["team", "first", "last", "position", "games", "number", "source"])
        out.writerows([p["team"], p["first"], p["last"], p["kind"], p["most"], "", ""] for p in men)
    print(f"{folder}: {len(rows)} teams. Fill in the numbers of {len(men)} men in numbers.csv" + (f", and home and road colors in kits.json for: {', '.join(bare)}" if bare else ""))


def make(folder, bank_path, packs, report):
    info = json.loads((folder / "season.json").read_text(encoding="utf-8"))
    kits = json.loads((folder / "kits.json").read_text())
    bank, original = Databank(bank_path), Original()
    scout = Scout(bank, original)
    teams, everyone = bank.season(info["year"])
    for name, code in info.get("moves", {}).items():    # traded men who are wanted at another of their clubs of the season
        found = [p for p in everyone if f"{p['first']} {p['last']}" == name and code in p["clubs"]]
        if len(found) != 1:
            sys.exit(f"moves: {name} did not play for {code} in {info['year']}")
        found[0].update(team=code, most=found[0]["stats"]["GP"])
    men = chosen(teams, everyone)
    scout.rate(men, teams)
    given(men, info.get("ratings", {}))
    known = {}
    for r in csv.DictReader((folder / "numbers.csv").open(encoding="utf-8")):
        known[r["team"], r["first"], r["last"], r["position"]] = number(r["number"])
    for p in men:
        p["number"] = known.get((p["team"], p["first"], p["last"], p["kind"]))
    missing = [f"{p['team']} {p['first']} {p['last']}" for p in men if p["number"] is None]
    if missing:
        sys.exit("no jersey number, and none is made up: " + ", ".join(missing))

    def special(ours, most):     # power play and penalty killing against the rest, in the original's proportions
        made = lambda t: ours(teams[t]) / most(teams[t])
        return made
    byte = {}
    for at, of in ((0, special(lambda r: -number(r["PKG"]), lambda r: number(r["PKC"]))), (1, special(lambda r: number(r["PPG"]), lambda r: number(r["PPC"])))):
        byte[at] = dict(zip(teams, like([of(t) for t in teams], [t["factors"][at] for t in original.teams.values()])))

    out = {n: bytearray() for n in ("teams", "key", "att", "career", "season")}
    home, away, rows, used = bytearray(), bytearray(), [], {}
    for place, spec in enumerate(info["teams"]):
        data = teams[spec["data"]]
        club = original.teams.get(spec["code"])
        roster, goalies, table = line_up([p for p in men if p["team"] == spec["data"]], info.get("lines", {}).get(spec["code"], {}), spec["code"])
        record = bytearray(TEAM)
        record[0:5] = cut(spec["code"], 5)
        record[5:26] = cut(club["city"] if club else data["name"], 21)
        record[0x1a:0x27] = cut(club["name"] if club else spec["name"], 13)
        record[0x27] = DIVISION.get(data["divID"], 0)
        struct.pack_into("<28i", record, 0x4c, *[-1] * 28)
        record[0xbc:0xec] = bytes(table)
        record[0x2dc:0x2e8] = bytes([byte[0][spec["data"]], byte[1][spec["data"]], 7, 3] + [7] * 8)
        for i, p in list(enumerate(roster)) + [(25 + i, p) for i, p in enumerate(goalies)]:
            struct.pack_into("<i", record, 0x4c + i * 4, len(out["key"]))
            entry = bytearray(KEY)
            entry[0:3] = bytes([place, p["number"], ord(p["pos"])])
            entry[3:19], entry[19:35] = cut(p["first"], 16), cut(p["last"], 16)
            struct.pack_into("<3i", entry, 0x24, len(out["att"]), len(out["career"]), len(out["season"]))
            out["key"] += entry
            out["att"] += ratings(p)
            out["career"] += career(p)
            out["season"] += bytes(0x36 if p["kind"] == "G" else 0x2f)
        out["teams"] += record
        row = {"code": spec["code"]}
        if spec.get("original"):
            row["original"] = club["index"]
        else:
            kit = kits[spec["data"]]
            for side, whole, wear in zip((home, away), original.palettes, (kit["home"], kit["road"])):
                record = palette(wear, whole[:PALETTE])
                if spec["code"] in CREST:
                    at = original.teams[spec["code"]]["index"] * PALETTE
                    crest(record, spec["code"], whole[at:at + PALETTE], spec.get("crest", {}))
                side += record
        rows.append(row)
        if spec["data"] in kits:        # without one a club of the original wears the HD kit of view/hd/styles.gd
            used[spec["code"]] = kits[spec["data"]]
    target = packs / info["id"]
    target.mkdir(parents=True, exist_ok=True)
    for name, data in out.items():
        (target / (name + ".db")).write_bytes(bytes(data))
    (target / "homepals.bin").write_bytes(home)
    (target / "awaypals.bin").write_bytes(away)
    if (folder / "logos").is_dir():
        shutil.copytree(folder / "logos", target / "logos", dirs_exist_ok=True)
    tool = runpy.run_path(str(ROOT / "tools/roster-pack.py"), run_name="season")
    pack = {"format": 1, "id": info["id"], "version": info["version"], "name": info["name"], "set": info["year"] - 1860,
            "tag": info["tag"], "short": info["short"], "lineup_intro": False, "teams": rows, "kits": used}
    (target / "pack.json").write_text(tool["text"](tool["seal"](target, pack)), encoding="utf-8")
    print(f"{target}: {len(rows)} teams, {len(men)} men")
    if report:
        tell(scout, teams, men, info)


# ------------------------------------------------------------------------------------------------
# how good it is
# ------------------------------------------------------------------------------------------------

def strength(men):
    """A team's level: its forwards and defenders by their place, the first goalie a sixth"""
    f, d, g = ([overall(p) for p in sorted((p for p in men if p["kind"] == k), key=overall, reverse=True)] for k in "FDG")
    return (sum(f[:6]) * 2 + sum(f[6:12])) / 18 * .5 + sum(d[:6]) / 6 * .33 + g[0] * .17


def tell(scout, teams, men, info):
    level = {}
    for kind in "FDG":
        hit, X, then = scout.tried[kind]
        for p, o in hit:
            level.setdefault(p["team"], []).append(dict(kind=kind, r=o["r"]))
    level = {t: strength(m) for t, m in level.items() if [p["kind"] for p in m].count("F") >= 9 and any(p["kind"] == "G" for p in m)}
    print("team level against points: the original %.2f" % together([*level.values()], [number(then[t]["Pts"]) for t in level]), end="")
    mine = {t: strength([p for p in men if p["team"] == t]) for t in teams}
    print(", this season %.2f" % together([*mine.values()], [number(teams[t]["Pts"]) for t in mine]))
    print("spread of the levels: the original %.2f, this season %.2f" % (spread([*level.values()]), spread([*mine.values()])))
    print(" ".join(f"{t} {v:.1f}/{teams[t]['Pts']}" for t, v in sorted(mine.items(), key=lambda x: -x[1])))
    card = lambda v: (v + 5) * 5
    for kind, count in (("F", 16), ("D", 10), ("G", 8)):
        print()
        for p in sorted((p for p in men if p["kind"] == kind), key=overall, reverse=True)[:count]:
            names = GOALIE if kind == "G" else SKATER
            print(f"{p['last']:12.12s} {p['team']} {card(overall(p)):3.0f}  " + " ".join(f"{names[b][:7]} {card(p['r'][b])}" for b in CORE[kind]))


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if a != "--report"]
    if len(args) == 4 and args[0] == "start" and args[3].isdigit():
        start(Path(args[1]), Path(args[2]), int(args[3]))
        sys.exit()
    if len(args) != 3:
        sys.exit(__doc__)
    make(Path(args[0]), Path(args[1]), Path(args[2]), "--report" in sys.argv)
