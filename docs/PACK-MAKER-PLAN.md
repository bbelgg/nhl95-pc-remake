# League maker plan (2027-01-01)

Goal: anyone can make a pack of teams, players, jerseys, logos and faces, without a command line, a Mac or a spreadsheet,
and play it a minute later.

Status: all six steps are built (2027-01-01): [installing](PACKS.md#installing), [`format` 2](PACKS.md#format-2), [the page](#what-the-page-can-do-now) and [online play](PACKS.md#online). Not tried yet by a person, in Safari or Firefox, or between two homes; nothing of steps 2 to 6 is on the site. [Every part of a pack](#every-part-of-a-pack) has its place. What a pack holds is in [PACKS-PLAN.md](PACKS-PLAN.md), real seasons are in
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

**Start**: *New league* · *Real NHL season* · *Open a pack* · *Looks for teams I have*. A pack is also the project: any zip
can be opened again and changed. Unfinished work is kept in the browser.

| Page | |
|---|---|
| **Teams** | City, name, code, division. Add, copy, reorder. |
| **Players** | A table for each team. Paste from a spreadsheet, or open a CSV file. Only name, position and number are needed. Ratings can be set one by one or with one slider (star, regular, reserve). Statistics for the cards, if there are any. Two men of one name are told apart by their team. |
| **Lines** | Made from the ratings at once; drag men to change them. Forwards, pairs, power play, penalty killing, and who starts in goal, with a warning when the lesser goalie does. |
| **Jerseys** | Home and road: eight colours, gloves if they are not like the pants, six stripe patterns, goalie pads and their leather. A drawing of front and back changes at once. *Take the colours from the logo* gives a first guess. |
| **Logos** | Drop pictures in; `TAP.png` finds its team. Up to three for a team: for everywhere, for dark cloth, for light cloth. Also what it wears on the chest in place of the logo, such as its name. Shown on light and dark cloth, on ice and on the scoreboard. A plain background is taken off, with a warning where that is not possible or the picture is small. Beside them the small logos of the classic graphics, made at once; each can be replaced by a retouched one. SVG becomes PNG here, as the browser game cannot read SVG. |
| **Faces** | Drop a photo in. The face is found, the points of eyes, mouth and jaw can be dragged, hair and beard are chosen. The result is shown in game size. A small photo, or one from the side, is for the goal card only, and the page says so. |
| **Masks** | For goalies, in place of a face. Drop one or two photos in, drag the points onto the cage and the edges, draw around the mask, pick its colors from the photo. The mask is shown from five sides and in game size. Or without a photo: a mask or a helmet with a cage, and two colors. |
| **Check and save** | Mistakes in plain words, each with a link to its place, and how much the pack holds: logos, jerseys, statistics, faces, masks. Photos of other people are left out of the file unless the box for them is ticked. Then *Save for the game*. |
| *on every page* | *Try it in the game*, in the header. *Pack* lists what is left to do, with links (`core/left.js`). |

**Ask an AI assistant**: the prompts of [GET-MORE.md](GET-MORE.md), filled in with the pack's own teams and players. The answer for
team colours is pasted back and read as it is.

**In the game: Extras > Roster packs.** Install, update and remove. *League maker* opens the page.

### And HD packs?

There are none for a maker: the HD graphics themselves (3D players, rink, stands) are part of the game ([HD.md](HD.md)), and the maker does not change them. What makes HD look
like *your* teams is in the roster pack: jerseys, logos, chest lettering and faces. Own rinks, boards or arenas would each be a feature of
the game first.

## What the page can do now

Built 2027-01-01, `maker/`: start with a new league of invented teams, open a pack (zip or folder, either format) or the example; details of the pack; teams; players with ratings and statistics, also pasted from a
spreadsheet; lines, where a click or dragging changes a place, and what the game would choose is shown from the start; jerseys, with a drawing in the game's own stripes, the colors of the logo as a first guess and an assistant's answer pasted in; logos dropped in one by one or all at once, with the plain background taken off, and the small classic ones; faces and masks looked through and removed; goalie masks made from photos, plain, or as a helmet with a cage ([GOALIE-MASKS.md](GOALIE-MASKS.md#in-the-pack-maker)); faces from photos, one by one or many at once, found by themselves and corrected with points ([FACES-ANYWHERE-PLAN.md](FACES-ANYWHERE-PLAN.md)); mistakes with a link to each; save as a zip. Every change can be undone, and unfinished work is kept in the browser.
*Try it in the game* hands the pack to the browser game beside the page: it opens, installs the pack and has its first two teams ready on the match page. A game that runs already takes it too, as soon as its menu shows. The pack waits in the browser's cache storage (`nhl95-maker`), apart from the saves (`maker/page/handover.js`, `tools/web/packs.js`, `PackInstall.take`). It is no saving: the version stays. *League maker* in Extras > Roster packs opens the page. On a computer it is there only when `nhl95/maker_page` in the project's settings has a public address (https), which is not decided yet.
*Looks for teams you have* makes a pack of only logos, faces and masks for teams that are in the game already, NHL 94-95 too ([PACKS.md](PACKS.md#looks-for-teams-that-are-there)). *League maker* in the browser game hands their names over; the desktop game saves them as `nhl95-teams.json`.
*Real NHL season* makes a pack from files of statistics that the maker has downloaded: the Hockey Databank's zip (1967-68 to 2011-12), or the season summaries of MoneyPuck.com. Files are known by their columns, not their names. It takes each team's 14 forwards,
7 defenders and 2 goalies of most games, their statistics, and the jerseys of `tools/season-kits.json`; from 1994-95 on clubs of the original wear what they wore then, and the page says so. Jersey numbers are in no such file: the page saves a list to fill in, has the question for an AI assistant, and makes
numbers up only when asked. *Players* can also put the statistics of a season into a pack that is open, matched by name, and make ratings from the statistics that a pack has.
*Guide*, at the top of every page, opens [MAKE-A-PACK.md](MAKE-A-PACK.md) in its own tab (`maker/guide.html`, `maker/core/guide.js`). `tests/maker/guide.mjs` checks that every button it names is on the screen. Players see the name League maker; folders and files keep the older one.
*Save to go on later* writes a second zip with the pictures that logos were made from (`work.json` and `work/`), which opens like a pack.

To try it: `tools/build-maker.sh`, then serve `tmp/maker-web` from this computer (`python3 -m http.server 8061 --bind 127.0.0.1 --directory tmp/maker-web`). Every browser build has it at `maker/index.html`.

| Where | What |
|---|---|
| `maker/core/` | `pack.js` opens and saves, `databases.js` reads `format` 1, `check.js` finds mistakes, `lines.js` makes the same lines as the game (`_line_up` in `rosters/PackBuild.gd`; change both together), `jersey.js` has the colors and the stripes (those of `view/hd/kit.gdshaderinc`), `logo.js` cuts logos and makes the small ones (as `tools/cut-logo.gd` and `view/ClassicLogos.gd`), `mask.js` makes goalie masks (as `tools/masks.gd`, with the same numbers), `face.js` paints faces (as `tools/faces/faces.swift`), `image.js` has the pixels, `work.js` what pictures were made from, `edit.js` and `league.js` change things, `zip.js`, `text.js`, `rules.js`, `invent.js` |
| `maker/core/`, seasons | `season.js` reads the files and makes the pack, `rate.js` makes ratings from statistics. Its weights are round numbers and hold none of the original's ratings; for 1986-87 and 1995-96 a man's overall is within about 2 points of what `tools/season-pack.py` learns from the original |
| `maker/page/` | `app.js` (what is open, undo, the draft) and one file for each page; `photo.js` is the photo with points to drag, `masks.js` and `faces.js` the windows of a mask and a face, `finder.js` finds faces |
| `tests/maker/` | The core in Node (`tools/check.sh` runs them), and `game.mjs`: every pack through the maker and then read by the game, which has to find the same teams, players, lines, statistics and colors. The lines that the page shows are compared with the game's place by place |
| `tests/web/maker.mjs` | The page in Chrome |

## Every part of a pack

What packs hold on 2027-01-01, and where the maker has it. `format` 2 has all of them since step 2 ([PACKS.md](PACKS.md#format-2)).

| Part | On the page | New in `format` 2 | Step |
|---|---|---|---|
| Teams, players, ratings | Teams, Players | | 3 |
| Lines, starting goalie | Lines | | 3 |
| Line-ups before the match in place of an anthem | Teams | | 3 |
| Statistics on the cards | Players | Columns for the season and the career | 3, from files in 5 |
| Jerseys, pads, leather | Jerseys | `gloves` | 3 |
| Clubs that look as in 1994-95 (`original`, `swap`) | Teams: *Looks as in 1994-95* | `original`, `swap` | 3 |
| Logos, `-dark`, `-light` | Logos | `-light` | 3 |
| Chest lettering (`-chest`) | Logos | `-chest-light`, `-chest-dark` | 3 |
| Small classic logos (`classic.json`) | Logos | The same file | 3 |
| Goalies' masks | Masks | `masks/`, as in `format` 1 | 4 |
| Faces, photos for the goal card | Faces | | 4 |
| How much it holds (`contents`) | Check and save | The game counts it itself | 2 |

Not in the maker: the five stripe patterns that were drawn for one club each.

### New versions of packs that are there

*Open a pack* takes any pack, also the six of today, and everything in it can be changed: teams, players and lines as well as looks. *Save* makes the next version of the same pack: the
same `id` and set number, `version` one higher. *Save as a new pack* gives it an ID of its own instead.

- **Today's packs are `format` 1**, with finished databases. The page reads teams, players, ratings, lines and statistics out of them. If only looks were changed, the databases go back byte for
  byte, so saved games and online play go on. If players were changed, the new version is `format` 2. `PackFormatTests` writes each pack as readable files and compares teams, players, ratings, lines, statistics
  and colors: all are the same. One thing shows: NHL 26-27 has two codes for four clubs, and its next version will show LAK, NJD, SJS and TBL in place of LA, NJ, SJ and TB. Rows such as `name (la)` in `faces.json` and `masks.json` have to follow.
- **After a change of players** leagues go on with their own copy. A saved game of the older version is kept but does not go on. Online the team goes with the pick, so the other player
  and the match server need neither version.
- **The game has to let it in.** `PackInstall` refuses a zip with the ID of a pack that came with the game, and `RosterPacks` takes the game's own one first. Both changed in step 2: an installed pack
  with a higher version comes before the game's own, and removing it brings that one back. When a later build brings a version as high or higher, the page of the packs says so and the player chooses.

### Looking through the faces, and dropping bad ones

Faces opens with all faces of a team side by side, each beside its photo and in game size, so that a bad one is seen at once. One click on each, or the Delete key:

| | On the ice | Goal card |
|---|---|---|
| **Remove** | The usual drawn face | No photo |
| **Goal card only** | The usual drawn face, in his own skin and hair color | His photo stays |

- No question is asked, as *Undo* brings it back, also later: the photo and its points stay in the work file until the player clears them. Several can be marked and removed together, and a filter shows those that the page itself is unsure of: small, turned or not surely a face.
- It works for packs that are opened, too, whoever made them. Masks, logos and small logos have the same *Remove*: a goalie then has the plain mask, a team no logo or the one that the game makes.
- **Removed has to mean removed.** Two things in the game would bring a face back, so step 2 changed them: a man without a row in `faces.json` gets the general face of his name, and an update without `faces.json` keeps the faces of the older version. The page
  writes `"none": true` in his row, and always a `faces.json`, even an empty one; the same for `masks.json`. Tests: remove one face, and all of them, save, update the pack in the game, and they are gone.

### Photos and points are kept

The pack holds only finished faces and masks. To move a point a week later the page needs the photo and the points, too. They stay in the browser, and *Save to go on later* writes
them into a second file, `<id>-work.zip`, which is for the maker alone. The game does not install it. The points of a mask are written as in `recipe.json` ([GOALIE-MASKS.md](GOALIE-MASKS.md#2-mark-them)), so masks made with the
commands can be opened as well.

### Size

The game installs at most 64 MB and 2000 files, and that stays. It is enough: as zips with all their faces NHL 26-27 is 11 MB, NHL 86-87 11 MB and NHL 95-96 9 MB (measured 2027-01-01), since
`tools/roster-pack.py zip` stores the faces as WebP. The folders are larger only because they hold PNG files. The page shows the size, and stores faces as WebP too. Not every browser can write WebP; there it needs an encoder of its own, or smaller
PNG files. A pack that is opened from such a folder gets WebP pictures when it is too large otherwise. If a pack is still too large, the page offers to leave out the faces of the men with the lowest ratings first.

## Who does what

| The page | The game |
|---|---|
| Writes only readable files and PNG pictures: `format` 2 of PACKS-PLAN.md | Makes the five databases and the classic colours from them each time it reads the pack |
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

- `maker/`: a page of plain HTML, CSS and JavaScript as in `tools/web`, without a framework or a build step. Tests run in Chrome with Node, as in
  `tests/web`.
- **Core**: modules in `maker/core/` that know nothing of the page: packs, rules, ratings, colors, masks, faces. Bytes in, bytes out, so Node tests them without a browser.
- **Zip**: `maker/core/zip.js`, our own small file: the browser itself packs and unpacks, so no library is needed. Limits on number and size are checked before anything is unpacked.
- **Hand-over in the browser**: the page puts the pack in the browser's cache storage, apart from the saves and from the HD pictures that `hd.js` keeps there. The game copies it to its files when it starts. The page never touches the saves, so it may be open beside the game.
- **The browser may clear its storage.** The page asks to keep it, and reminds of saving the zip.
- **Jersey drawing**: flat, in SVG. The exact look is one click away, as the game's menu shows the real 3D player (`KitPreview`).
  Showing him on the page would mean loading the whole game there; only if the drawing is not enough.
- **Site**: the styles are in `maker/index.html`, so the site's rules stay as they are.

### Plain JavaScript, not Blood

A core in the new language [Blood](https://github.com/anomalyco/blood) was considered and left out (2027-01-01). It is three weeks old and promises no stable versions yet, every developer would need its compiler, and
the page needs JavaScript anyway for the face finder, the pictures and the hand-over to the game. The work is small for a browser: a pack is some 11 MB, a face 128 x 128 pixels.

### Set numbers

Saves, leagues and online picks know a set by a number from 1 to 250. PACKS-PLAN.md would change all of them to IDs, its biggest job. This is
smaller and does the same:

- A pack that players make has only an ID. The game gives it a free number from 5 to 48 on that computer and remembers the pair, also after the pack is
  removed. 1 to 4 are ours, and seasons have 49 and up.
- That number never leaves the computer. Online sends the ID and the checksum, and each side looks up its own number. This needs a new `GAME_VERSION`.
- A league notes the IDs beside its numbers, so that it can say which pack it needs.

### Faces without a Mac

The plan is on a page of its own: [FACES-ANYWHERE-PLAN.md](FACES-ANYWHERE-PLAN.md). In short: [MediaPipe Face Landmarker](https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker) finds the face in the browser, on every
computer alike, and its points can be dragged or set by hand. The painting moves from `faces.swift` to JavaScript. Program and model are served by us and loaded only when Faces is opened, so no photo goes to anyone.

This was the one uncertain part, so it was tried first on its own (2027-01-01): it works, and on hard photos better than the Mac tool ([results](FACES-ANYWHERE-PLAN.md#what-the-trial-showed)).

## Order

Each step is useful without the next.

| | Step | Size | Afterwards |
|---|---|---|---|
| 1 | **Packs in the game**: Extras > Roster packs on the desktop and in the browser, for today's `format` 1. Built. | Medium | A finished pack, such as NHL 86-87, is installed from a zip |
| 2 | **`format` 2**: the game makes a pack from readable files. An installed newer version comes before a pack of the game's own, and a face or mask that was removed stays away. Set numbers as above, as packs without one come with it. The rules, an invented sample league, a small pack of each format for the tests. | Medium | A pack can be made in a text editor or by an AI assistant. Built 2027-01-01 |
| 3 | **The maker**: teams, players, lines, jerseys, logos with the small ones, new versions of today's packs, check, save, *Try it in the game*. Built. | Large | Anyone can make a league |
| 4 | **Masks, then faces ([plan](FACES-ANYWHERE-PLAN.md)), then add-ons**: looks for a set that is there, also NHL 94-95. Masks first, as they need no face finder. The same recipe has to give the same mask as `tools/masks.sh`. Built. | Medium; the trial of faces small, at any time | Own masks and faces without a Mac |
| 5 | **Real seasons** in the maker, from the statistics. Built. | Medium | *Real NHL season* |
| 6 | **Online without installing**: the team goes with the player's pick (about 1 KB, [PACKS.md](PACKS.md#online)). Built. | Medium | A team of one's own can be played against anybody, through the match server too. The other player sees its jerseys, not its faces and logos |

## Safety

As in PACKS-PLAN.md: only data and pictures, limits on number and size before anything is read, texts shown as plain text. The game never relies on
the page's checks, as a zip can come from anywhere.

## Changes to the other plans

- *Extras > Packs > Make a season* of SEASON-PACKS-PLAN.md became *Real NHL season* on this page. Every season of the files can be made;
  one without all its jersey numbers counts as unfinished and is not saved as a pack before they are there.
- "Sets by ID" and "the league maker page" of PACKS-PLAN.md are replaced by steps 1 and 3 here.

## Open questions

1. **A public page?** Suggested: yes, but only after step 3 has been tried on the invite-only site.
2. **Can NHL 94-95 be a starting point?** Suggested: no ratings leave the game. For faces and logos the game can save a list of
   names and team codes. Rosters are already edited in the Central Registry.
3. **The notice of the Hockey Databank.** Its exact wording was not found. Such a pack says "Statistics from the Hockey Databank project, a free collection of hockey statistics" in its terms.
4. *Settled: nowhere.* The maker downloads the files, and the page reads them. **Where may the season data be?** The licence of the statistics allows it anywhere with its notice, but real players are kept out of the
   public repository so far. Suggested: step 5 on the invite-only site first.
