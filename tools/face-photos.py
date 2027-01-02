#!/usr/bin/env python3
"""Finds a photo for each skater of a roster pack and makes the faces of them (docs/GET-MORE.md#faces).
Needs a Mac, as tools/faces.sh does.

tools/face-photos.py find <pack>            old stickers and hockey cards of each man, from the years around the season
tools/face-photos.py find <pack> --stickers only the stickers: quicker, and for 1987 to 1994 mostly portraits
tools/face-photos.py find <pack> --cards    only the cards: can run at the same time as the stickers
                                            With --missing only of those who have no good photo in choice.csv yet
tools/face-photos.py find <pack> --commons  Wikimedia Commons, for those who still have no good one: first the picture that is known as his, and when it
                                            is run again after choose, others of him. For today's seasons begin with this one
tools/face-photos.py choose <pack>          the best photo of each: choice.csv, and sheets to look at
                                            With --new only those are on the sheets whose hair is not filled in yet
                                            With --general a man who has a general face (tools/faces.sh without --pack) keeps that
                                            With --better a man gets another photo when a clearly better one has come
tools/face-photos.py refuse <pack> <name>...         not this photo: somebody else, a cage in front of his face. choose then takes the next best one of him
tools/face-photos.py pick <pack> <name> <file>       this photo of him, whatever choose thinks; the file as in choice.csv, such as commons/first-last_2022_0.jpg
tools/face-photos.py fill <pack> <answers.csv>       hair and beards into choice.csv, from lines of name,hair,length,beard. Says what it does not understand
tools/face-photos.py make <pack> [name]     the faces, from choice.csv, into the pack
                                            Only those that are new or changed, so it can be run as often as you like. With --all every one again, as after a
                                            change of tools/faces

<pack> is the ID of an installed pack, or its folder. Everything is kept in private/photos/<id>/, and each command goes on where it
was stopped. In choice.csv the column helmet stays empty: whether he wears one in the photo is found out. Where the face shows that it was wrong, write yes or
no there. In a dim photo his skin comes out too dark: write the right color, such as #d8a47e, in the column skin. Where the face on the ice looks bad, write card in the column good and run make with his name: the photo is then for the goal card only, and
find --missing looks for a better one. A photo of your own: put it there as own/first-last.jpg, and it comes first.

The photos are other people's: they are for your own use, and private/ is not in this repository."""
import collections, concurrent.futures, csv, difflib, fcntl, json, math, os, re, struct, subprocess, sys, time, unicodedata, urllib.error, urllib.parse, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AGENT = {"User-Agent": "nhl95-face-photos/1.0"}
CARDS = "https://collectibles.com/register/"
STICKERS = "https://nhlhockeystickers.com/sitemap_index.xml"     # a shop: its site map has the name and the picture of each
FEW = 4                # stickers of one man
MOST = 7               # cards of one man
LARGE = 90             # pixels across a face that needs no better photo; a scanned sticker needs more, it is only dots of print
# What stands in choice.csv for the color of his hair, seen in daylight
HAIR = {"black": "#1f1814", "dark": "#33241a", "brown": "#4f3825", "light": "#735538", "blond": "#a5824f", "red": "#84482a", "gray": "#8b8680"}
# What tells a hockey card from one of another sport
CLUBS = ["hockey", "nhl", "defense", "leftwing", "rightwing", "goaltender", "ducks", "bruins", "sabres", "flames", "blackhawks", "avalanche", "northstars", "redwings",
         "oilers", "whalers", "canadiens", "devils", "islanders", "nordiques", "senators", "flyers", "penguins", "sharks", "blues", "lightning",
         "mapleleafs", "canucks", "capitals", "rockies", "seals", "barons"]
FIELDS = ["player", "file", "year", "hair", "length", "beard", "good", "note", "helmet", "skin"]


class Site:
    """One server: a request at a time, slower when it struggles, and no more when it says no."""
    def __init__(self, pace):
        self.pace, self.wait = pace, 60

    def get(self, url):
        for _ in range(6):
            time.sleep(self.pace)
            try:
                data = urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60).read()
                self.wait = 60
                return data
            except urllib.error.HTTPError as e:
                if e.code == 403:
                    sys.exit(f"{url}: the site does not want this. Stopped.")
                if e.code < 500 and e.code != 429:
                    return None
                again = int(e.headers.get("Retry-After") or 0) if str(e.headers.get("Retry-After") or 0).isdigit() else 0
                rest = max(self.wait, again)
                print(f"  {urllib.parse.urlsplit(url).netloc} says {e.code}: waiting {rest} s", flush=True)
            except OSError as e:
                rest = self.wait
                print(f"  {e}: waiting {rest} s", flush=True)
            time.sleep(rest)
            self.wait = min(self.wait * 2, 900)
        sys.exit(f"{url}: no answer. Try again later, it goes on from here.")


def slug(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower().replace("'", "").replace(".", "")).strip("-")


def bare(name):
    return re.sub(r" \([^)]*\)$", "", name)


class Pack:
    def __init__(self, given):
        places = [Path(given), ROOT / "private/packs" / given,
                  Path.home() / "Library/Application Support/Godot/app_userdata/NHL Hockey/packs" / given]
        self.folder = next((p for p in places if (p / "pack.json").exists()), None)
        if not self.folder:
            sys.exit(f"There is no roster pack {given}")
        self.folder = self.folder.resolve()      # faces.sh works in the repository's folder, and takes a name alone for another pack
        info = json.loads((self.folder / "pack.json").read_text())
        self.id, self.year = info["id"], info["set"] + 1860      # season packs (docs/SEASON-PACKS-PLAN.md), else from the name: NHL 26-27
        named = re.search(r"\b(\d\d)-(\d\d)\b", info["name"])
        if not 1910 <= self.year <= 2100 and named and (int(named[1]) + 1) % 100 == int(named[2]):
            self.year = int(named[1]) + (2000 if int(named[1]) < 60 else 1900)
        for k, word in enumerate(sys.argv):
            if word == "--year":
                self.year = int(sys.argv[k + 1])
        if not 1910 <= self.year <= 2100:
            sys.exit("Which season is it? Add --year and its first year")
        self.photos = ROOT / "private/photos" / self.id
        self.photos.mkdir(parents=True, exist_ok=True)
        (ROOT / "private/photos/.gdignore").touch()
        said = subprocess.run([ROOT / "tools/faces.sh", "names", "--pack", self.folder], capture_output=True, text=True, check=True).stdout
        found = [line.split("  ")[0] for line in said.splitlines()]
        count = collections.Counter(bare(n) for n in found)
        # Two teams with one name: two men, or one who moved. The team stays, to look at.
        self.men = [n if count[bare(n)] > 1 else bare(n) for n in found]

    def ratings(self):
        """{name: all his ratings together}: whose photo to get first"""
        teams, key, att = ((self.folder / n).read_bytes() for n in ("teams.db", "key.db", "att.db"))
        best = collections.Counter()
        for at in range(0, len(teams) - 0x2e7, 0x2e8):
            for man in struct.unpack_from("<25i", teams, at + 0x4c):       # the skaters
                if man >= 0:
                    first, last = (key[man + o:man + o + 16].split(b"\0")[0].decode("latin1") for o in (3, 0x13))
                    a = struct.unpack_from("<i", key, man + 0x24)[0]
                    best[f"{first} {last}"] = max(best[f"{first} {last}"], sum(att[a + 1:a + 20]))
        return best

    def book(self, name):
        path = self.photos / name
        return json.loads(path.read_text()) if path.exists() else {}

    def keep(self, name, data):
        path = self.photos / name
        path.with_suffix(".new").write_text(json.dumps(data, indent=1, ensure_ascii=False))
        path.with_suffix(".new").replace(path)

    def note(self, src, file, where):
        """Where a picture is from. Two searches can write at the same time."""
        with (self.photos / ".lock-sources").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            src.update(self.book("sources.json"))
            src[file] = where
            self.keep("sources.json", src)


def worth(cards, year):
    """The cards to get: near the season, large scans first, no drawings and no two men on one."""
    rows, seen, out = [], set(), []
    for name, (url, w, h) in cards.items():
        y = int(name[:4])
        if "/" in name or h < w or h < 240 or abs(y - year) > 9 or re.search(r"(?i)drawing|kraft|auto|jersey|logo|sketch|coin|puck|mini|disc|legend|retro", name):
            continue
        rows.append((abs(y - year) + (0 if h >= 700 else 1.5 if h >= 340 else 4), y, name, url))
    for row in sorted(rows):
        # Topps and O-Pee-Chee share their pictures
        kind = re.sub(r"\b(RC|UER|SP|ERR|VAR|AS|LL|TL)\b|O-Pee-Chee|Topps|\s+", "", row[2])
        if kind not in seen:
            seen.add(kind)
            out.append(row)
    return out[:MOST]


def stickers(pack):
    site = Site(1)
    index = pack.photos.parent / "stickers.json"        # for every pack: {"1987-panini-112-walt-poddubny": picture}
    if not index.exists():
        every = {}
        for page in re.findall(r"<loc>([^<]*product-sitemap[^<]*)", (site.get(STICKERS) or b"").decode()):
            for one in (site.get(page) or b"").decode().split("<url>")[1:]:
                name, picture = re.search(r"/product/([^/<]+)/", one), re.search(r"<image:loc>([^<]+)", one)
                if name and picture:
                    every[name[1]] = picture[1]
        if not every:
            sys.exit("The list of stickers is not there any more")
        index.write_text(json.dumps(every, indent=0))
    of, src = collections.defaultdict(list), pack.book("sources.json")
    other = pack.book("names.json")          # a man's name on the cards; two men of one name need "Greg Adams (NJ)" here
    men = {slug(other.get(n) or other.get(bare(n)) or bare(n)): n if n in other else bare(n) for n in pack.men}
    near = []
    for key, url in json.loads(index.read_text()).items():
        part = re.match(r"((?:19|20)\d\d)-(.*?)-(?:[a-z]{0,3}\d+|[a-z])-(.+)$", key)
        if part and abs(int(part[1]) - pack.year) <= 9 and not re.search(r"proof|mini|puffy|album|stamps|bashan|french|pieces|\bof\b", key):
            near.append((part, key, url))
    called(men, {part[3] for part, _, _ in near})
    for part, key, url in near:
        if part[3] in men:
            # O-Pee-Chee and Topps have no name on the front, and often two men on one.
            of[men[part[3]]].append((abs(int(part[1]) - pack.year - .6) + (0 if "panini" in part[2] else 4), int(part[1]), key, url))
    (pack.photos / "stickers").mkdir(exist_ok=True)
    everyone = list(dict.fromkeys(men.values()))
    # the best of everyone first, then the next ones
    good = {bare(row["player"]) for row in table(pack) if row["good"] == "yes" and row["file"].startswith(("own/", "stickers/"))}
    for rank, man, (_, year, key, url) in sorted((i, n, one) for n, man in enumerate(everyone) for i, one in enumerate(sorted(of[man])[:FEW])):
        man = everyone[man]
        if rank and bare(man) in good:       # he has a fine one already
            continue
        file = f"stickers/{slug(man)}_{year}_{re.match(r"(.*?-(?:[a-z]{0,3}[0-9]+|[a-z]))-", key[5:])[1]}.jpg"
        if file not in src:
            if save(pack, file, site, url):
                pack.note(src, file, {"player": man, "year": year, "what": key, "from": url})
    print(f"{sum(bool(v) for v in of.values())} of {len(everyone)} men have stickers", flush=True)


def called(men, names):
    """Adds the other spellings of a name: Ray for Raymond Bourque, Ozolnish for Ozolinsh. Only says the ones that are less sure."""
    alike = lambda a, b: difflib.SequenceMatcher(None, a, b).ratio()
    for man in [m for m in men if m not in names]:
        first, _, last = man.partition("-")
        for name in sorted(names - set(men)):
            f, _, l = name.partition("-")
            if (l == last and f[:3] == first[:3]) or (f == first and l[0] == last[0] and alike(l, last) > .8) or name.replace("-", "") == man.replace("-", "") or name.endswith("-" + man):
                print(f"{men[man]}: the stickers of {name}")
                men[name] = men[man]
            elif (l == last and f[0] == first[0]) or alike(name, man) > .88:
                print(f"{men[man]}: is {name} the same man? If so, put the name in names.json")


def save(pack, file, site, url):
    """The picture, from another season's pack if it is there."""
    had = next((p for p in pack.photos.parent.glob(f"*/{file}") if p.stat().st_size), None)
    data = had.read_bytes() if had else site.get(url)
    if data:
        part = pack.photos / (file + ".part")
        part.write_bytes(data)
        part.replace(pack.photos / file)
    return bool(data)


def find(pack):
    pages, pictures, lists, src = Site(4), Site(.7), pack.book("cards.json"), pack.book("sources.json")
    (pack.photos / "cards").mkdir(exist_ok=True)
    # what was found for another season is not asked for again
    others = [{n: json.loads((d / n).read_text()) if (d / n).exists() else {} for n in ("cards.json", "sports.json")}
              for d in pack.photos.parent.iterdir() if d.is_dir() and d != pack.photos]
    good = {bare(r["player"]) for r in table(pack) if r["good"] == "yes"} if "--missing" in sys.argv else set()
    for man in dict.fromkeys(bare(n) for n in pack.men):
        if man in good:
            continue
        if man not in lists:
            other = next((o for o in others if man in o["cards.json"]), None)
            if other:
                lists[man] = other["cards.json"][man]
                pack.keep("cards.json", lists)
                if slug(man) in other["sports.json"]:
                    pack.keep("sports.json", {**pack.book("sports.json"), slug(man): other["sports.json"][slug(man)]})
        if man not in lists:
            # names.json: {"Raymond Bourque": "Ray Bourque"}, where a site writes him another way
            page = pages.get(CARDS + slug(pack.book("names.json").get(man, man)))
            text = page.decode("utf-8", "replace").replace('\\"', '"') if page else ""
            found = re.findall(r'"name":"((?:19|20)[^"]*)","front_image":\{"url":"([^"]*)","metadata":\{[^}]*?"width":(\d+),"height":(\d+)', text)
            lists[man] = {a: [u, int(w), int(h)] for a, u, w, h in found if man.split()[-1].lower() in a.lower()}
            sport = re.search(r"target_values%5B\d%5D=(Hockey|Baseball|Football|Basketball|Soccer|Golf|Boxing|Wrestling|Racing|Tennis)\b", text)
            if sport and sport[1] != "Hockey":      # he played both, or it is the page of a namesake: see strangers
                pack.keep("sports.json", {**pack.book("sports.json"), slug(man): sport[1]})
            pack.keep("cards.json", lists)
        for _, year, name, url in worth(lists[man], pack.year):
            file = f"cards/{slug(man)}_{year}_{url.rsplit('/', 1)[1][:8]}.jpg"
            if file in src:
                continue
            save(pack, file, pictures, url)
            pack.note(src, file, {"player": man, "year": year, "what": name, "from": url})
    print(f"{sum(bool(v) for v in lists.values())} of {len(lists)} men have cards there, {len(src)} pictures")


def commons(pack):
    """Wikidata tells who he is by his name, his work and the year he was born. Then his picture there, and once that is looked at
    (choose) and not good, the newest ones of his own category."""
    site, pictures, src = Site(3), Site(1.5), pack.book("sources.json")
    (pack.photos / "commons").mkdir(exist_ok=True)
    sizes = pack.book("measured.json")
    good = {bare(r["player"]) for r in table(pack) if r["good"] == "yes"}
    # a small face, as on today's stickers, is good enough only while there is no larger one
    fine = {bare(r["player"]) for r in table(pack) if r["good"] == "yes" and (sizes.get(r["file"]) or [0, 0, 0])[2] >= LARGE * (2.2 if r["file"].startswith("stickers/") else 1)}
    looked = {bare(r["player"]) for r in table(pack)}
    done, people = pack.book("commons.json"), pack.book("people.json")
    everyone = list(dict.fromkeys(bare(m) for m in pack.men))
    names = [n for n in everyone if n not in fine and (n not in done or n not in people)]
    for at in range(0, len(names), 60):
        some = names[at:at + 60]
        ask = """SELECT ?n ?img ?born ?cat WHERE { VALUES ?n { %s } { ?p rdfs:label ?n } UNION { ?p skos:altLabel ?n }
            ?p wdt:P106 wd:Q11774891; wdt:P569 ?born OPTIONAL { ?p wdt:P18 ?img } OPTIONAL { ?p wdt:P373 ?cat } }""" % " ".join(json.dumps(n) + "@en" for n in some)
        said = site.get("https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": ask, "format": "json"}))
        rows = [{k: v["value"] for k, v in r.items()} for r in json.loads(said)["results"]["bindings"]]
        for name in some:
            mine = [r for r in rows if r["n"] == name and r["born"][:4].isdigit() and 17 <= pack.year - int(r["born"][:4]) <= 45]
            done[name] = sorted({r["img"].replace("http:", "https:") for r in mine if "img" in r})
            people[name] = sorted({r["cat"] for r in mine if "cat" in r})
        pack.keep("commons.json", done)
        pack.keep("people.json", people)
    spelled(pack, [n for n in everyone if n not in fine and not done.get(n) and not people.get(n)], done, people)
    api = "https://commons.wikimedia.org/w/api.php?" + urllib.parse.urlencode({"action": "query", "format": "json", "prop": "imageinfo",
        "iiprop": "url|mime|size|extmetadata", "iiextmetadatafilter": "DateTimeOriginal", "iiurlwidth": 960}) + "&"

    def of(pages):
        """(title, year or None, address) of each photo"""
        for page in pages:
            info = (page.get("imageinfo") or [{}])[0]
            if info.get("mime") in ("image/jpeg", "image/png") and info.get("width", 0) >= 200:
                when = re.search(r"(?:19|20)\d\d", (info.get("extmetadata") or {}).get("DateTimeOriginal", {}).get("value", "")) or re.search(r"(?:19|20)\d\d", page["title"])
                yield page["title"], int(when[0]) if when else None, info.get("thumburl") or info["url"]

    def get(name, k, title, year, url):
        file = f"commons/{slug(name)}_{year or 2015}_{k}.jpg"
        data = pictures.get(url)
        if data:
            (pack.photos / file).write_bytes(data)
            pack.note(src, file, {"player": name, "year": year, "what": title, "from": "https://commons.wikimedia.org/wiki/" + urllib.parse.quote(title.replace(" ", "_"))})
    plainly = lambda title: urllib.parse.unquote(title).replace("_", " ").split("/")[-1].removeprefix("File:")
    have = {(v["player"], plainly(v["what"])) for f, v in src.items() if f.startswith("commons/")}
    want = [(plainly(url), name, k) for name, urls in done.items() for k, url in enumerate(urls[:2]) if name not in fine and (name, plainly(url)) not in have]
    stars = pack.ratings()
    want.sort(key=lambda w: (w[2], -stars[w[1]]))       # the best players first, as the site lets through about 100 in 10 minutes
    for at in range(0, len(want), 50):          # 50 in one question, as the site asks for
        some = want[at:at + 50]
        said = json.loads(site.get(api + urllib.parse.urlencode({"titles": "|".join("File:" + t for t, _, _ in some)})))["query"]
        found = {plainly(title): (title, year, url) for title, year, url in of(said.get("pages", {}).values())}
        for title, name, k in some:
            if title in found:
                get(name, k, *found[title])
    for name in everyone:
        if name in good or name not in looked and done.get(name) or name in pack.book("categories.json") or not people.get(name):
            continue
        said = json.loads(site.get(api + urllib.parse.urlencode({"generator": "categorymembers", "gcmtype": "file", "gcmlimit": 50, "gcmtitle": "Category:" + people[name][0]})))
        photos = [one for one in of(said.get("query", {}).get("pages", {}).values()) if (name, plainly(one[0])) not in have]
        for k, one in enumerate(sorted(photos, key=lambda one: abs((one[1] or pack.year - 15) - pack.year))[:5]):
            get(name, 2 + k, *one)
        pack.keep("categories.json", {**pack.book("categories.json"), name: len(photos)})
    print(f"{sum(bool(v) for v in done.values())} of {len(done)} men have a picture on Wikimedia Commons, {sum(bool(v) for v in people.values())} a page of them")


def spelled(pack, names, done, people):
    """Those whom Wikidata has in another spelling, Jiri Kulich as Jiří: its search does not mind accents. Many names in one question."""
    site, asked = Site(5), pack.book("spelled.json")
    names = [n for n in names if n not in asked]
    for at in range(0, len(names), 20):
        some = names[at:at + 20]
        ask = """SELECT ?n ?img ?born ?cat WHERE { VALUES ?n { %s }
            SERVICE wikibase:mwapi { bd:serviceParam wikibase:endpoint "www.wikidata.org"; wikibase:api "EntitySearch" .
                bd:serviceParam mwapi:search ?n; mwapi:language "en"; mwapi:limit "5" . ?p wikibase:apiOutputItem mwapi:item }
            ?p wdt:P106 wd:Q11774891; wdt:P569 ?born OPTIONAL { ?p wdt:P18 ?img } OPTIONAL { ?p wdt:P373 ?cat } }""" % " ".join(map(json.dumps, some))
        said = site.get("https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": ask, "format": "json"}))
        rows = [{k: v["value"] for k, v in r.items()} for r in json.loads(said)["results"]["bindings"]] if said else []
        for name in some:
            mine = [r for r in rows if r["n"] == name and r["born"][:4].isdigit() and 17 <= pack.year - int(r["born"][:4]) <= 45]
            asked[name] = len(mine)
            done[name] = sorted({*done.get(name, []), *(r["img"].replace("http:", "https:") for r in mine if "img" in r)})
            people[name] = sorted({*people.get(name, []), *(r["cat"] for r in mine if "cat" in r)})
        pack.keep("spelled.json", asked)
        pack.keep("commons.json", done)
        pack.keep("people.json", people)


def measured(pack):
    """The largest face of each picture: x, y, width, how far he looks aside and leans, and how sharp it is"""
    known = pack.book("measured.json")
    files = [p for d in ("own", "stickers", "cards", "commons") for p in sorted((pack.photos / d).glob("*.*")) if p.suffix in (".jpg", ".jpeg", ".png")]
    names = {p.relative_to(pack.photos).as_posix(): p for p in files}
    new = [n for n in names if n not in known]
    if new:
        said = subprocess.run([ROOT / "tools/faces.sh", "look"], input="\n".join(str(names[n]) for n in new), capture_output=True, text=True, check=True).stdout
        for line in said.splitlines():
            part = line.split("\t")
            known[Path(part[0]).relative_to(pack.photos).as_posix()] = [float(x) for x in part[1:]]
        for n in new:
            known.setdefault(n, None)
        pack.keep("measured.json", known)
    return {n: known[n] for n in names if known[n]}


def strangers(pack, names):
    """The cards on which the name of another man of the pack is printed and not his own, as the sites mix some up, and
    those from the page of another sport on which no hockey club is named. And those without any name that could be read."""
    known = pack.book("read.json")
    named = ("cards/", "stickers/")
    new = [n for n in names if n.startswith(named) and n not in known]
    if new:
        said = subprocess.run([ROOT / "tools/faces.sh", "read"], input="\n".join(str(pack.photos / n) for n in new), capture_output=True, text=True, check=True).stdout
        known.update((Path(a).relative_to(pack.photos).as_posix(), b) for a, _, b in (line.partition("\t") for line in said.splitlines()))
        pack.keep("read.json", known)
    letters = lambda t: re.sub(r"[^a-z]", "", unicodedata.normalize("NFKD", t).encode("ascii", "ignore").decode().lower())
    others = {letters(bare(n)): bare(n) for n in pack.men}
    who = {slug(n): slug(bare(n)) for n in pack.men}        # greg-adams-nj is greg-adams on his card
    sports = pack.book("sports.json")
    wrong, unread = {}, set()
    for name in names:
        text, own = letters(known.get(name, "")), Path(name).stem.split("_")[0]
        if own in sports and name.startswith("cards/") and not any(club in text for club in CLUBS):
            wrong[name] = sports[own]
            continue
        if not name.startswith(named) or letters(who.get(own, own).split("-")[-1]) in text:
            continue
        other = next((n for o, n in others.items() if o in text and slug(n) != who.get(own, own)), None)
        if other:
            wrong[name] = other
        else:
            unread.add(name)
    return wrong, unread


def table(pack):
    path = pack.photos / "choice.csv"
    return [{**r, "helmet": r.get("helmet") or "", "skin": r.get("skin") or ""} for r in csv.DictReader(path.open(encoding="utf-8"))] if path.exists() else []


def choose(pack):
    best = collections.defaultdict(list)
    photos = measured(pack)
    wrong, unread = strangers(pack, photos)
    refused = pack.book("refused.json")
    for name, other in sorted(wrong.items()):
        print(f"{name}: not used, it is of {other}")
    for name, (x, y, w, yaw, roll, quality) in photos.items():
        if name in wrong or name in refused:
            continue
        stem = Path(name).stem.split("_")
        year = int(stem[1]) if len(stem) > 1 and stem[1].isdigit() else pack.year
        if abs(roll) > 35 or w < 28 or abs(yaw) > 62:       # a scan on its side, or too small or turned even for the goal card
            continue
        # Without a name it may be anybody.
        mark = (.2 if name in unread else 1) * (1 if abs(yaw) < 30 and w > 56 else .5) * min(w, 140) / 140 * math.exp(-(yaw / 38) ** 2) * (.35 + quality) * math.exp(-abs(year - pack.year) / 11)
        best[stem[0]].append((mark + 9 * name.startswith("own/"), name, year, x, y, w, yaw))
    book = json.loads((ROOT / "private/faces/faces.json").read_text())["faces"] if "--general" in sys.argv else {}
    before, rows, heads = {r["player"]: r for r in table(pack)}, [], []
    for man in pack.men:
        row = before.get(man, dict.fromkeys(FIELDS, ""))
        found = sorted(best.get(slug(man), []) + best.get(slug(bare(man)), []), reverse=True)
        if bare(man).lower() in book and not any(f[1].startswith("own/") for f in found):
            rows.append({**dict.fromkeys(FIELDS, ""), "player": man, "file": "general"})
            continue
        now = next((f[0] for f in found if f[1] == row["file"]), 0)
        if "--better" in sys.argv and found and row["note"] != "picked" and row["file"] not in ("none", "general") and found[0][0] > 1.4 * now and found[0][1] != row["file"]:
            row = {**row, "file": "", "hair": "", "length": "", "beard": "", "helmet": "", "skin": ""}
        # What somebody has written stays, unless his photo is another now.
        if found and row["note"] != "picked" and not (row["file"] and row["hair"] and row["file"] not in wrong and row["file"] not in refused) and row["file"] not in ("none", "general"):
            name, year, _, _, w, yaw = found[0][1:]
            row = {**row, "file": name, "year": year, "good": "yes" if abs(yaw) < 30 and w > 56 else "card"}
        rows.append({**row, "player": man})
        for name, *box in [(f[1], *f[3:6]) for f in found if f[1] == row["file"] and not ("--new" in sys.argv and row["hair"])][:1]:
            heads.append((pack.photos / name, *box, f"{man}|{row['year']} {row['good']}{' name?' if name in unread else ''} {row['hair']} {row['beard']}"))
    write(pack, rows)
    for old in pack.photos.glob("sheet-*.png"):
        old.unlink()
    for at in range(0, len(heads), 60):
        lines = "\n".join("\t".join(map(str, h)) for h in heads[at:at + 60])
        subprocess.run([ROOT / "tools/faces.sh", "sheet", pack.photos / f"sheet-{at // 60 + 1:02}.png"], input=lines, text=True, check=True)
    print(f"{sum(r['file'] not in ('', 'none') for r in rows)} of {len(rows)} men have a photo, {sum(r['good'] == 'yes' for r in rows)} a good one. Look at the sheets in {pack.photos}.\n"
          f"Then fill hair ({', '.join(HAIR)} or #rrggbb), length (short, neck, long) and beard (none, stubble, moustache, goatee, full)\n"
          "in choice.csv. A photo of the wrong man: write none in place of its file.")


def write(pack, rows):
    with (pack.photos / "choice.csv").open("w", newline="", encoding="utf-8") as f:
        out = csv.DictWriter(f, FIELDS)
        out.writeheader()
        out.writerows(rows)


def refuse(pack, names):
    rows, refused = table(pack), pack.book("refused.json")
    for name in names:
        row = next((r for r in rows if r["player"].lower() == name.lower()), None)
        if row is None or row["file"] in ("", "none", "general"):
            print(f"{name}: " + ("he has no photo" if row else "nobody of that name is in choice.csv"))
            continue
        refused[row["file"]] = row["player"]
        row.update(dict.fromkeys(("file", "year", "hair", "length", "beard", "good", "note", "helmet", "skin"), ""))
    pack.keep("refused.json", refused)
    write(pack, rows)
    print("Now choose again")


def pick(pack, name, file):
    rows, sizes = table(pack), pack.book("measured.json")
    mine = [r for r in rows if r["player"].lower() == name.lower()]
    if not mine or not (pack.photos / file).is_file():
        sys.exit(f"{name} is not in choice.csv" if not mine else f"There is no {pack.photos / file}")
    if not sizes.get(file):
        sys.exit(f"No face is found in {file}. Is it a new one? choose looks at it first")
    year = re.search(r"_(\d{4})", Path(file).stem)
    for row in mine:
        row.update(file=file, year=year[1] if year else pack.year, good="yes" if abs(sizes[file][3]) < 30 and sizes[file][2] > 56 else "card", note="picked", helmet="")
    write(pack, rows)
    print(f"{mine[0]['player']} has {file}. His hair and beard stay as they were: look whether they fit")


def fill(pack, file):
    rows = table(pack)
    men, filled = {r["player"].lower(): r for r in rows}, 0
    known = {"hair": HAIR, "length": ("short", "neck", "long"), "beard": ("none", "stubble", "moustache", "goatee", "full")}
    for line in csv.reader(open(file, encoding="utf-8")):
        if len(line) < 4 or line[0].lower() == "player":
            continue
        name, *values = (v.strip() for v in line[:4])
        row = men.get(name.lower())
        bad = [v for (k, allowed), v in zip(known.items(), values) if v not in allowed and not (k == "hair" and re.fullmatch("#[0-9a-fA-F]{6}", v))]
        if row is None or bad:
            print(f"{name}: " + (f"{', '.join(bad)} is not one of the words" if row else "nobody of that name is in choice.csv"))
            continue
        for same in rows:           # two men of one name in one team, as Vancouver's two Elias Petterssons, share a line
            if same["player"] == row["player"]:
                same.update(zip(known, values))
                filled += 1
    write(pack, rows)
    print(f"{filled} filled, {sum(r['file'] not in ('', 'none', 'general') and not r['hair'] for r in rows)} still to do")


def wanted(r):
    """What his face was made from: another one is needed when it changes"""
    return [r[k] for k in ("file", "hair", "length", "beard")] + [r["helmet"]] * (r["helmet"] != "") + [r["skin"]] * (r["skin"] != "")


def make(pack, only):
    rows, made, work = table(pack), pack.book("made.json"), []
    for r in rows:
        if not r["file"] or r["file"] in ("none", "general") or (only and bare(r["player"]) not in only and r["player"] not in only):
            continue
        if not r["hair"]:
            print("No hair color yet:", r["player"])
        elif only or "--all" in sys.argv or made.get(r["player"]) != wanted(r):
            work.append(r)

    def one(r):
        return r, subprocess.run([ROOT / "tools/faces.sh", "add", r["player"], pack.photos / r["file"], "--hair", HAIR.get(r["hair"], r["hair"]), "--length", r["length"] or "short",
                                  "--beard", r["beard"] or "none", *(("--helmet", r["helmet"]) if r["helmet"] else ()), *(("--skin", r["skin"]) if r["skin"] else ()), *(("--card",) if r["good"] == "card" else ()), "--pack", pack.folder], capture_output=True, text=True)

    def stale(name):
        subprocess.run([ROOT / "tools/faces.sh", "remove", name, "--pack", pack.folder], capture_output=True)
        del made[name]

    # a photo that was refused since takes its face along
    has = {r["player"] for r in rows if r["file"] not in ("", "none", "general")}
    for name in [n for n in made if n not in has]:
        stale(name)
    subprocess.run([ROOT / "tools/faces.sh", "list", "--pack", pack.folder], capture_output=True)      # builds the program, once
    count = 0
    with concurrent.futures.ThreadPoolExecutor(4) as some:
        for r, done in some.map(one, work):
            if done.returncode:
                print(f"{r['player']}: {(done.stderr or done.stdout).strip().splitlines()[-1]}")
                continue
            made[r["player"]] = wanted(r)
            count += 1
    pack.keep("made.json", made)
    print(f"{count} faces made, {len(made)} in all, in {pack.folder / 'faces'}")


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("find", "choose", "refuse", "pick", "fill", "make") or sys.argv[1] in ("refuse", "fill") and len(sys.argv) < 4 or sys.argv[1] == "pick" and len(sys.argv) != 5:
        sys.exit(__doc__)
    pack = Pack(sys.argv[2])
    # choosing can go on while the photos are still coming
    lock = (pack.photos / (".lock-choice" if sys.argv[1] != "find" else ".lock-stickers" if "--stickers" in sys.argv else ".lock-commons" if "--commons" in sys.argv else ".lock")).open("w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)      # gone with the process
    except OSError:
        sys.exit("Another one is at work on this pack")
    if sys.argv[1] == "find":
        if "--commons" in sys.argv:
            commons(pack)
        else:
            if "--cards" not in sys.argv:
                stickers(pack)
            if "--stickers" not in sys.argv:
                find(pack)
    elif sys.argv[1] == "choose":
        choose(pack)
    elif sys.argv[1] == "refuse":
        refuse(pack, sys.argv[3:])
    elif sys.argv[1] == "pick":
        pick(pack, *sys.argv[3:])
    elif sys.argv[1] == "fill":
        fill(pack, sys.argv[3])
    else:
        make(pack, [a for a in sys.argv[3:] if not a.startswith("--") and not a.isdigit()])


if __name__ == "__main__":
    main()
