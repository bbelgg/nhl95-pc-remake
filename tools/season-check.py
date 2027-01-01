#!/usr/bin/env python3
"""Compares the statistics behind a season pack with a second source, Wikipedia.

tools/season-check.py <season folder> <hockey databank .zip>

Each skater's games, goals, assists and points are looked for on the page of his club's season, and then on his own
page. It prints how many are the same and every line that differs, the best players first: look those up by hand. The
pages are kept in tmp/season-check/, so a second run asks for nothing."""
import csv, io, json, re, subprocess, sys, time, unicodedata, zipfile
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
KEPT = ROOT / "tmp/season-check"
API = "https://en.wikipedia.org/w/api.php"
AGENT = "nhl95-season-check/1.0"
AT_ONCE = 25                # pages in one request
PAUSE = 3                   # seconds between requests


def table(bank, name):
    path = next(n for n in bank.namelist() if n.lower().split("/")[-1] == name.lower())
    return list(csv.DictReader(io.TextIOWrapper(bank.open(path), "utf-8", errors="replace")))


def plain(text):
    return unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()


def clean(row):
    """A table row of a page as plain text, without what only sets its looks."""
    row = re.sub(r"<ref.*?(/>|</ref>)", "", row, flags=re.S)
    row = re.sub(r"\{\{sort(?:name)?\|([^|}]*)\|([^|}]*).*?\}\}", r"\1 \2", row, flags=re.I)
    row = re.sub(r"\[\[(?:[^|\]]*\|)?([^\]]*)\]\]", r"\1", row)
    row = re.sub(r'(?:align|style|bgcolor|width|scope|class|data-sort-value|rowspan)\s*=\s*("[^"]*"|\S+)', "", row)
    return plain(row.replace("'''", "").replace("''", "").replace("−", "-").replace("–", "-"))


def fetch(titles):
    """{title: wikitext}, for the titles as they were asked for."""
    out = {}
    for i in range(0, len(titles), AT_ONCE):
        more = {}
        while more is not None:
            asked = dict(action="query", prop="revisions", rvprop="content", rvslots="main", redirects="1", format="json",
                titles="|".join(titles[i:i + AT_ONCE]), **more)
            command = ["curl", "-sS", "--fail", "--retry", "5", "--retry-max-time", "600", "-m", "60", "-A", AGENT, "-G", API]
            for k, v in asked.items():
                command += ["--data-urlencode", f"{k}={v}"]
            got = json.loads(subprocess.run(command, capture_output=True, check=True).stdout)
            names = defaultdict(list)
            for kind in ("normalized", "redirects"):
                for r in got["query"].get(kind, []):
                    names[r["to"]] += names[r["from"]] + [r["from"]]
            for page in got["query"]["pages"].values():
                for title in [page["title"]] + names[page["title"]] if "revisions" in page else []:
                    out[title] = page["revisions"][0]["slots"]["main"]["*"]
            more = got.get("continue")
            time.sleep(PAUSE)
    return out


def kept(name, titles):
    path = KEPT / name
    pages = json.loads(path.read_text()) if path.exists() else {}
    new = [t for t in titles if t not in pages]
    if new:
        found = fetch(new)
        pages.update({t: found.get(t, "") for t in new})
        KEPT.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(pages))
    return pages


def numbers(row):
    return [int(n) for n in re.findall(r"(?<![\w.])[-+]?\d+(?![\w.%])", row)]


def has(rows, line):
    return any(row[i:i + 4] == line for row in rows for i in range(len(row)))


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    year = json.loads((Path(sys.argv[1]) / "season.json").read_text())["year"]
    bank = zipfile.ZipFile(sys.argv[2])
    span = f"{year}–{(year + 1) % 100:02d}"
    people = {r["playerID"]: r for r in table(bank, "Master.csv")}
    clubs = {r["tmID"]: f"{span} {r['name']} season" for r in table(bank, "Teams.csv") if r["year"] == str(year)}
    pages = kept(f"clubs-{year}.json", list(clubs.values()))
    rows = {c: [clean(r) for r in re.split(r"\n\|-|\n\{\||\n===?", pages[t])] for c, t in clubs.items()}
    same, left = 0, []
    count = lambda v: int(float(v or 0))
    for r in table(bank, "Scoring.csv"):
        if r["year"] != str(year) or r["tmID"] not in rows or r["pos"] == "G" or not count(r["GP"]):
            continue
        man = people[r["playerID"]]
        line = [count(r["GP"]), count(r["G"]), count(r["A"]), count(r["G"]) + count(r["A"])]
        own = [numbers(x) for x in rows[r["tmID"]] if re.search(rf"\b{re.escape(plain(man['lastName']))}\b", x)]
        if has(own, line):
            same += 1
        else:
            left.append((line, r["tmID"], f"{man['firstName']} {man['lastName']}"))
    print(f"{span}: {same} skaters are the same on the pages of {sum(bool(pages[t]) for t in clubs.values())} of {len(clubs)} clubs")
    names = sorted({n for _, _, n in left})
    men = kept(f"men-{year}.json", names)
    others = [n + " (ice hockey)" for n in names if "NHL" not in men[n]]
    men.update({t.removesuffix(" (ice hockey)"): x for t, x in kept(f"men-{year}-others.json", others).items() if x} if others else {})
    ok, differs, unknown = 0, [], []
    season = re.compile(rf"{year}\s*-\s*(?:{(year + 1) // 100})?{(year + 1) % 100:02d}")
    for line, club, name in left:
        own = [numbers(x) for x in map(clean, re.split(r"\n\|-", men[name])) if season.search(x) and re.search(r"\bnhl\b", x)]
        if has(own, line):
            ok += 1
        elif own:
            differs.append((line[3], club, name, line, [row[2:8] for row in own]))
        else:
            unknown.append((line[3], club, name))
    print(f"{ok} more on the players' own pages")
    print(f"{len(differs)} differ (a man of two clubs often has one line for both):")
    for _, club, name, line, own in sorted(differs, reverse=True):
        print(f"  {club} {name}: {line}, there {own}")
    print(f"{len(unknown)} not found: " + ", ".join(f"{n} ({c}, {p} points)" for p, c, n in sorted(unknown, reverse=True)))


if __name__ == "__main__":
    main()
