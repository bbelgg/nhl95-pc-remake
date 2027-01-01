# Pack maker plan (2027-01-01)

Goal: anyone can make a pack of teams, players, jerseys, logos and faces, without a command line, a Mac or a spreadsheet,
and play it a minute later.

Status: step 1 is built (2027-01-01, [PACKS.md](PACKS.md#installing)), the rest is a plan. What a pack holds is in [PACKS-PLAN.md](PACKS-PLAN.md), real seasons are in
[SEASON-PACKS-PLAN.md](SEASON-PACKS-PLAN.md). This page is about the tool: where it lives, what it does and in which order
it is built.

## Where it lives

**A web page of its own beside the game, and a small Packs page in the game.** The page makes packs, the game installs them. A
pack is one zip file, so the two need nothing else from each other.

| | Verdict |
|---|---|
| Inside the game's menus | No. The menus are made for a gamepad and a 384x216 picture. Making a pack is typing, tables, colour pickers, photos and files. The browser's engine is built without the larger controls and reads no zip (`tools/web/engine_profile.py`). |
| **A page beside the game** | **Yes.** The browser has all of that ready. It works on Windows, Mac and Linux, for players of the desktop game too. |
| A web app with a server | No. Accounts, storage and other people's logos and photos on our server, for nothing that the page cannot do by itself. |
| A desktop program | No. Three systems to build and sign for, and the same work inside. |

The same files are served in two places:

1. **With every browser build**, at `maker/`. It has the same address as the game, so **Try it in the game** hands the pack
   over without a file.
2. **As a public page** of the public repository (GitHub Pages), for players of the desktop game. It can be public because it holds
   nothing of the original game and no real teams. There the pack is saved as a file and opened in the game.

Everything stays on the maker's computer: photos and logos are never sent anywhere. There is no gallery and no upload. People pass
on their zip themselves.

## What the player sees

**Start**: *New league* · *New season of real teams* · *Looks for teams I have* · *Open a pack*. A pack is also the project: any zip
can be opened again and changed. Unfinished work is kept in the browser.

| Page | |
|---|---|
| **Teams** | City, name, code, division. Add, copy, reorder. |
| **Players** | A table for each team. Paste from a spreadsheet, or open a CSV file. Only name, position and number are needed. Ratings can be set one by one or with one slider (star, regular, reserve). |
| **Jerseys** | Home and road: eight colours, six stripe patterns, goalie pads. A drawing of front and back changes at once. *Take the colours from the logo* gives a first guess. |
| **Logos** | Drop pictures in; `TAP.png` finds its team. Shown on light and dark cloth, on ice and on the scoreboard, with a warning for a white box or a small picture. SVG becomes PNG here, as the browser game cannot read SVG. |
| **Faces** | Drop a photo in. The face is found, the points of eyes, mouth and jaw can be dragged, hair and beard are chosen. The result is shown in game size. A goalie has *Mask* beside his face: drop a photo in, drag eight points onto it, pick the colors; or only a shape and two colors. |
| **Check and save** | Mistakes in plain words, each with a link to its place. Then *Try it in the game* or *Save the pack*. |

**Ask an AI assistant**: the prompts of [GET-MORE.md](GET-MORE.md), filled in with the pack's own teams and players. The answer for
team colours is pasted back and read as it is.

**In the game: Extras > Roster packs.** Install, update and remove. *Make a pack*, which opens the page, comes with the page.

### And HD packs?

There are none for a maker: the HD graphics themselves (3D players, rink, stands) are part of the game ([HD.md](HD.md)), and the maker does not change them. What makes HD look
like *your* teams is in the roster pack: jerseys, logos, chest lettering and faces. Own rinks, boards or arenas would each be a feature of
the game first.

## Who does what

| The page | The game |
|---|---|
| Writes only readable files and PNG pictures: `format` 2 of PACKS-PLAN.md | Makes the five databases and the classic colours from them when it installs |
| Finds the face and paints it | Draws what it gets |
| Makes ratings from statistics | Gets finished ratings |
| Checks while you type | Checks again, trusting nothing |

- **Why the game makes the databases**: the classic colours need a piece of the player's own game files, which a public page cannot have.
  It uses whole numbers only, so every computer gets the same databases and online play can compare them.
- **Why ratings are finished in the pack**: they come from fractions, which may round differently on another machine. So the formula
  of SEASON-PACKS-PLAN.md moves from the game to the page.
- **One list of rules** for both: `data/pack-rules.json` has the fields, limits and pattern names. The page and the game read it, and the
  same good and broken packs test both.

### What is there already

Each of these is a command today, and works on any pack. They are what the page is built from: the same rules, the same words for mistakes, and results to test it against.

| Page | Command | What moves over |
|---|---|---|
| Players | `tools/recent-season.py`, `tools/season-pack.py` | Ratings from statistics. The page cannot fetch them itself, as the sites do not let other pages read them: the maker opens the file of the season that the player has downloaded |
| Jerseys | `tools/team-colors.py` | Colour names, changing one part, every mistake at once. **The classic colours need nothing of the original game** when the pack has any already, so the page can make those too |
| Logos | `tools/cut-logo.sh`, `tools/classic-logos.sh` | Taking off a plain background with its three switches, and the warning when that is not possible. Small logos in the manner of 1994 |
| Faces | `tools/face-photos.py`, `tools/faces.sh` | Which of several photos is the best: size, turned aside, sharpness, years from the season |
| Masks | `tools/masks.sh` ([guide](GOALIE-MASKS.md)) | Finding from the points how the head is turned, flattening, reducing to a few colors. It needs no face finder and no Mac |
| Check and save | `tools/roster-pack.py report`, `check`, `zip` | What is missing, for each team |

`tests/tools/pack_tools.py` and `CutLogoTests` test them on an invented pack. The page has to pass the same cases.

Finding photos stays with the commands and the AI prompts: a page may not read other sites, and searching for hundreds of men takes hours.

## How it is built

- `maker/`: a page of plain HTML, CSS and JavaScript as in `tools/web`, without a framework. Its core may be in Blood, see below. Tests run in Chrome with Node, as in
  `tests/web`.
- **Zip**: Blood's `zip` package, or a small reader and writer of our own on the browser's `DecompressionStream`.
- **Hand-over in the browser**: the page puts the pack in the browser's cache storage, apart from the saves, as `hd.js` does with the HD
  pack. The game copies it to its files when it starts. The page never touches the saves, so it may be open beside the game.
- **The browser may clear its storage.** The page asks to keep it, and reminds of saving the zip.
- **Jersey drawing**: flat, in SVG. The exact look is one click away, as the game's menu shows the real 3D player (`KitPreview`).
  Showing him on the page would mean loading the whole game there; only if the drawing is not enough.
- **Site**: `nhl95-web.nginx` has to learn the type of `.css` files. The rest of its rules should do.

### Blood

[Blood](https://github.com/anomalyco/blood) (MIT) is a new language that compiles to WebAssembly. Read on 2027-01-01, not tried yet:

| Part | State | For the maker |
|---|---|---|
| The language, 0.0.29 | Three weeks old. "Early pre-alpha", no backward compatibility before 1.0. | Usable when one version is pinned |
| Its `zip` and `csv` packages | Zip checks paths, limits and checksums | Just what opening a stranger's pack needs |
| [blood-web](https://github.com/anomalyco/blood-web), for whole pages | Six days old. "Do not rely on it. It may change entirely or be removed without notice." | Too early. The face finder and the hand-over to the game need JavaScript of our own, and it is made for pages without any. |

Suggested: **the core in Blood, the page in plain JavaScript.** The core reads, checks and writes packs, makes ratings and paints faces: bytes in, bytes
out. It is built with the compiler alone, without blood-web. The finished `.wasm` goes into git, as the browser's engine does, so nobody else needs Blood to
build the game.

A trial comes before step 3: open the NHL 86-87 pack, change a name, save it, and the game accepts it; broken zips are refused; it runs
in Chrome, Safari and Firefox. If it fails, the core is JavaScript too, and nothing else in this plan changes. It needs the Blood compiler and `wasm-ld` on the
developer's computer.

### Set numbers

Saves, leagues and online picks know a set by a number from 1 to 250. PACKS-PLAN.md would change all of them to IDs, its biggest job. This is
smaller and does the same:

- A pack that players make has only an ID. The game gives it a free number from 5 to 48 on that computer and remembers the pair, also after the pack is
  removed. 1 to 4 are ours, and seasons have 49 and up.
- That number never leaves the computer. Online sends the ID and the checksum, and each side looks up its own number. This needs a new `GAME_VERSION`.
- A league notes the IDs beside its numbers, so that it can say which pack it needs.

### Faces without a Mac

`tools/faces/faces.swift` finds the face with macOS's Vision and does the rest itself. The rest moves to JavaScript. For finding the face:
[MediaPipe Face Landmarker](https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker) (Apache 2.0). It gives 478 points and
how far the head is turned, and runs in the browser. Its model is 3.8 MB. Model and program are served by us and loaded only when Faces is
opened, so no photo goes to anyone.

**This is the one uncertain part, so it is tried first on its own**: the photos that already have faces go through it and are compared
with what `tools/faces.sh` made. The averages that a face is measured against (`USUALS`) have to be measured again, as its points are not in the same places.
If it is not good enough, the maker places the points by hand; the painting is the same.

## Order

Each step is useful without the next.

| | Step | Size | Afterwards |
|---|---|---|---|
| 1 | **Packs in the game**: Extras > Roster packs on the desktop and in the browser, for today's `format` 1. Built. | Medium | A finished pack, such as NHL 86-87, is installed from a zip |
| 2 | **`format` 2**: the game makes a pack from readable files. Set numbers as above, as packs without one come with it. The rules, an invented sample league, a small pack of each format for the tests. | Medium | A pack can be made in a text editor or by an AI assistant |
| 3 | **The maker**: teams, players, jerseys, logos, check, save, *Try it in the game*. | Large | Anyone can make a league |
| 4 | **Faces, masks and add-ons**: looks for a set that is there, also NHL 94-95. | Medium; the trial small, at any time | Own faces without a Mac |
| 5 | **Real seasons** in the maker, from the statistics. | Medium | *New season of real teams* |
| 6 | **Online without installing**: the room sends the team (about 3 KB). | Medium | Until then both players need the pack. The match server needs it too, so only *Play a friend* by code works with packs of one's own. |

## Safety

As in PACKS-PLAN.md: only data and pictures, limits on number and size before anything is read, texts shown as plain text. The game never relies on
the page's checks, as a zip can come from anywhere.

## Changes to the other plans

- *Extras > Packs > Make a season* of SEASON-PACKS-PLAN.md becomes *New season of real teams* on this page. Only seasons whose jersey numbers are
  known are offered as finished, as decided there. 1986-87 is the first.
- "Sets by ID" and "the pack maker page" of PACKS-PLAN.md are replaced by steps 1 and 3 here.

## Open questions

1. **A public page?** Suggested: yes, but only after step 3 has been tried on the invite-only site.
2. **Can NHL 94-95 be a starting point?** Suggested: no ratings leave the game. For faces and logos the game can save a list of
   names and team codes. Rosters are already edited in the Central Registry.
3. **Where may the season data be?** The licence of the statistics allows it anywhere with its notice, but real players are kept out of the
   public repository so far. Suggested: step 5 on the invite-only site first.
