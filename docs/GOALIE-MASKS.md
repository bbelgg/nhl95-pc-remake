# Goalie masks

With the HD graphics a goalie can wear his own mask, made from real photos of it. The mask is some 40 pixels wide in a window of 2560 x 1440 and half of that in a
small one, so the large shapes and the colors count and fine detail is lost. Why, and what was measured: [GOALIE-MASKS-PLAN.md](GOALIE-MASKS-PLAN.md).

Real masks only: never one that an AI drew, and nothing added that no photo shows. They are made from other people's photos, so they stay in `private/` or in
your own pack, like faces. Without a mask of his own a goalie has the plain one in his team's colors. The classic graphics do not change.

## From start to end

| | Step | With |
|---|---|---|
| 1 | Choose the goalies | `tools/masks.sh goalies <pack>` |
| 2 | Find one to three photos of each mask, from the right season | [Find photos](#1-find-photos) |
| 3 | Look through them and enlarge the good ones | `tools/masks.sh sheet`, `tools/masks.sh crop` |
| 4 | Mark the points and pick the colors: `recipe.json` | [Mark them](#2-mark-them) |
| 5 | Make the masks and compare them with the photos | `tools/masks.sh <photos> <masks>`, `look-<name>.png` |
| 6 | Look at them in a match, before and after | `tools/masks.sh match` |
| 7 | Write down who was left out and why, then test and publish | [Test and publish](#5-test-and-publish) |

Most of the work is looking: finding the right season's photo and reading the points. The computer's part is seconds for each mask.

## In the league maker

The [league maker](PACK-MAKER-PLAN.md) does steps 3 to 5 without commands: *Faces and masks*, *Goalies*, *Make a mask*. Choose a photo and draw a box around the mask. The points are
then near their places and the colors are guessed; drag the points until the yellow ring lies on the cage. *Draw around the mask* is `outline`, *Leave a part out* is `skip`. The same points and colors give the same
picture as the tool (`maker/core/mask.js`; `tests/maker/game.mjs` compares them). A plain mask in one color, or a helmet with a cage, needs no photo.

A pack that is opened with its `recipe.json` has the points and colors of its masks there. Choose the photo they belong to, by its name in the recipe, and go on. The photos stay in
the browser and in *Save to go on later*, never in the pack.

## The files

`masks/` in the [roster pack](PACKS.md), or `private/masks/` for NHL 1994-95:

| File | |
|---|---|
| `masks.json` | What the game reads: a row for each goalie, by his name in small letters, or `name (team)` where two men share a name |
| `martin-brodeur.png` | His mask flattened, 256 x 256 pixels. Clear where no photo shows it |
| `recipe.json` | What the tool reads: the photos, the points on them and the colors. The game does not need it |

A row of `masks.json`: `file` (left out when there is only color), `shape` (`mask`, or `helmet` for a player's helmet with a cage), `shell` (the color where no photo
shows the mask), `cage` (the color of the bars), and for people `season`, `from` and `license`. A helmet without `shell` has the color of the jersey's helmet.

A mask is for its own set only: Patrick Roy of Colorado does not get his Montreal mask. It is the same with both jerseys, and it follows a goalie traded in a league.

## Choose the goalies

```bash
tools/masks.sh goalies private/packs/<id>
```

It lists the pack's goalies by the sum of their ratings, with their place in the club and who has a mask already. `original` in place of the folder is NHL 94-95. Names in `masks.json`
that no goalie of the pack has are listed at the end.

Take the first goalie of each club. The second one plays only when somebody picks him. If rosters or ratings change later, run it again: the order changes, and a traded
goalie's mask belongs to his old club.

## 1. Find photos

One from the front is enough, and a second from the side helps. The forehead and the top matter most, the chin least.

| Source | |
|---|---|
| collectibles.com, `/register/<first-last>` | Scans of cards, 800 x 1100 pixels: the best for the 1990s. Wait four seconds between pages |
| nhlhockeystickers.com | Panini stickers of every season. Smaller, but the year is certain. Portraits are often without the mask |
| Wikimedia Commons | The newest seasons, with free licenses |
| The club's or the painter's own page about the mask | The newest seasons. Read the terms first |

Goalies change masks nearly every year, so the season counts. A card of 1994-95 often has a photo from the spring of 1994. Follow each site's robots.txt and terms.
If a site refuses scripts, use another one.

A prompt for an AI assistant that can search the web:

```text
Find real photos of the goalie masks listed below, for a private hobby project.
For each goalie I need one sharp photo from the front, in which the forehead and the top of the mask show, and if possible one from the side.
- The mask must be the one he wore in the season I name. Say how you know the season: the card's set and year, or the date of the photo.
  If he had two that season, take the one he wore longer. If he wore a helmet with a cage, say so, with its color at home and on the road.
- At least 100 pixels across the mask. No drawings, no replicas, no figures, no pictures from games.
- Never generate, redraw, enlarge or retouch a mask with AI. If there is no good photo, say so and leave him out.
- Respect each site's terms and robots.txt.
Give for each: the goalie, the season, the page's address, the picture's address, who owns it or its license, and from which side it is.

Season: 1994-95
Goalies: Martin Brodeur (New Jersey), ...
```

Put the photos into `private/photos/<id>/masks/`, which no build contains, and note for each its address and what it is (`sources.json` there). That folder is not in git: the
photos are only on the computer where they were fetched, and the recipe has the addresses to fetch them again.

Then look through them, and enlarge those that show a mask:

```bash
tools/masks.sh sheet tmp/sheet.png private/photos/<id>/masks/*.jpg
```

```bash
tools/masks.sh crop tmp/crop.png private/photos/<id>/masks/<photo>.jpg 300 10 220
```

The three numbers are the left and upper edge of a square and its size, in pixels of the photo. The picture is 500 pixels wide with a line at each tenth, and the command prints how
its places become places of the photo.

### Which photo is of the right season

- A card or sticker of a year was mostly photographed in the season before. 1987 stickers show 1986-87, and cards of 1995-96 can show either.
- The jersey helps: a new design dates the photo. Washington's blue jersey with the eagle came in 1995.
- A photo from a year later is good only if something from the right season shows the same mask, even if it is small.
- If a goalie had two masks in the season, take the one he wore longer or is remembered for, and write the other down.
- No good photo: leave him out and say so. He keeps the plain mask, and nothing looks broken.

## 2. Mark them

Write a row for each goalie in `recipe.json` in the pack's folder `masks/`. An AI assistant that sees pictures can do it; the sheet in step 3 shows whether it is right.

```json
{"Test Goalie": {
  "shape": "mask", "season": "1994-95", "from": "1995 card 12", "license": "private use only",
  "shell": "#17181d", "cage": "#f5f7fa",
  "colors": {"#17181d": ["#14120f", "#2a2622"], "#f5f7fa": ["#ece8de", "#b8b0a4"], "#c8142a": ["#b8262c"]},
  "photos": [{
    "file": "test-goalie-1995.jpg", "page": "https://...", "blur": 2,
    "points": {"brow": [203, 143], "low": [205, 292], "left": [120, 195], "right": [360, 195], "top": [260, 33], "west": [118, 0], "east": [398, 0], "chin": [210, 418]},
    "outline": [[118, 200], [150, 90], [260, 33], [380, 110], [385, 260], [280, 410], [150, 300]],
    "skip": []
  }]
}}
```

Places are pixels of the photo, from its upper left corner. Left and right are as you see them.

| | |
|---|---|
| `brow`, `low` | The middle of the cage's upper and lower edge. With a turned head they move to the side too |
| `left`, `right` | The ends of the cage. One is enough when the other is hidden |
| `top`, `west`, `east` | How far the mask reaches up (only the second number counts) and to the sides (only the first). One side is enough |
| `chin` | The tip of the chin, where it shows |
| `outline` | Around the mask, so that nothing behind it gets on it |
| `skip` | More areas to leave out, such as a stick before the mask |
| `colors` | The few colors of the mask, and for each what it looks like on the photo, in light and in shadow. Pick them from the photo |
| `blur` | How many pixels are taken as one. Higher for a small or coarsely printed picture, 1 for the smallest |

A goalie with a helmet needs only `shape`, `shell` and `cage`, and no photo in the recipe. Leave `shell` out if photos show his helmet with one jersey only: it then has the color
of each jersey's helmet. Give it if photos show the same color with both, as with Dominik Hasek and Chris Osgood.

Each place of the mask comes from the photo that sees it straightest, so:

- Put in a second photo only if it is as good as the first. A blurred one from the front takes the forehead away from a sharp one from the side.
- If two photos meet on a figure, such as a skull or an animal, it breaks in the middle. Cover it with `skip` in all but one.

## 3. Make them

```bash
tools/masks.sh private/photos/<id>/masks private/packs/<id>/masks
```

Add a name in quotes for one goalie. It works wherever the game does, and takes some three seconds for each.

Then look at `look-<name>.png` beside the photos. The yellow ring must lie on the cage, and the blue line on the middle of the mask. If not, correct the points. Below is the mask from
five sides, large and in the size of a match. Spots in the wrong color mean that a color is missing in `colors`, or one too many.

| What you see | What helps |
|---|---|
| The ring is beside the cage, or "off by" is more than a sixth of the width | Correct `brow` and `low` first. With a turned head they lie on the cage's middle bar, not in the middle of the picture |
| White areas are full of spots of another color | Too dark an example in that other color. Give white its shadow color too, such as `#b8b0a4` |
| One color takes over another | Their examples are too near each other. Add examples to the one that loses, take the palest from the other |
| Spots of print all over | A higher `blur` |
| Thin lines are gone | They would be gone in the game too. Leave them |
| The jersey or the net is on the mask | A tighter `outline` |
| One side is plain | No photo shows it. Find one, or leave it so: it is never mirrored |

In the game the masks show after the next start, with the HD graphics on. Then run `tools/roster-pack.py sum <pack>`: Extras > Roster packs tells how many goalies have one, and the browser build stops while that number is old. `tools/roster-pack.py zip <pack> <file> --faces` takes them along, and a newer version of a pack without
masks keeps those that are there.

## 4. Look at them in a match

```bash
tools/masks.sh match private/packs/<id> MTL QUE tmp
```

The computer plays a match, home team first, and both goalies are pictured at the same moments with the plain mask above and their own below. It needs the HD graphics and a screen,
and takes about a minute. The visitors' goalie shows his front, the one at home mostly his back, so let the one you want to see be the visitor. A second goalie's mask is seen
with his name at the end, for the visitors:

```bash
tools/masks.sh match private/packs/<id> BOS NYR tmp "Mike Richter"
```

The mask is good if it is told from the plain one at a glance and its main colors are right. More is not seen in play.

## 5. Test and publish

- `tools/check.sh`, `tools/test.sh FaceTests`, and the full suites once: `tools/test.sh`, `private/test.sh`.
- Masks are only pictures. They need no new `GAME_VERSION` and no new `version` in `pack.json`: its checksums do not cover them (`sum` only counts them), and a new number would stop saved games.
- In this project `private/` is a git repository of its own. Commit `masks/` there, with `masks.json`, the pictures, `recipe.json` and `.gdignore`, and the texts here. The release
  wants both clean ([RELEASE.md](RELEASE.md)).
- After the build, `build/web/hd/index.json` must list the new files in the set of the faces. Then `tests/web/hd.mjs` and `tests/web/online.mjs` ([WEB.md](WEB.md#tests-in-a-real-browser)).
- Update the lists below and the entry in [CHANGELOG.md](../CHANGELOG.md).
- Before anything leaves the private site, remember whose photos they are: `NHL95_HD_FACES=0` builds without faces and masks.

## How it works

- `view/hd/masks.gd` finds the goalie's row when he comes on the ice and gives it to `live.gdshader`. The 3D model does not change: a helmet with a cage is the same head, bent and painted.
- **The flat picture**: its middle looks ahead and some 29 degrees up, as the camera looks down on a bowed head. The distance from the middle is the angle from there, 115 degrees at the edge.
  The numbers `MASK_SIZE`, `AHEAD`, `AROUND` and the cage's place are in both the shader and `tools/masks.gd`, and a test compares them.
- **The tool** works out from the points how the head is turned, takes each place of the mask from the photo that sees it straightest, and gives it the nearest of the mask's colors. Light counts less than
  hue there, because of shine and shadow. The cage is left out, as the game draws it.
- **Nothing is mirrored**: a side that no photo shows is plain.
- Builds have the masks as exact WebP, 3 to 8 KB each. They come and go with the faces of the same set ([HD.md](HD.md#in-the-browser)).
- `tools/mask-aids.gd` has the commands `goalies`, `sheet`, `crop` and `match` of `tools/masks.sh`.
- Tests: `tools/test.sh FaceTests`, with invented masks. They cover whose mask is found, that none comes from another set or stays on the next goalie, broken files, leagues, and the
  tool itself: an invented mask drawn as a photo is found again.

## What there is

| Set | |
|---|---|
| NHL 94-95 | Ed Belfour, Patrick Roy, Dominik Hasek (blue helmet with a cage), Felix Potvin, Martin Brodeur, Mike Richter, Curtis Joseph, John Vanbiesbrouck, Bill Ranford, Tom Barrasso |
| NHL 86-87 | Masks: Ron Hextall, Mike Liut, Patrick Roy, Clint Malarchuk, Grant Fuhr. Helmets with a cage: Bob Sauve (white), Bill Ranford (black), Glen Hanlon, Mike Vernon, Andy Moog (the color of the jersey's helmet) |
| NHL 95-96 | Masks: Daren Puppa, Jim Carey, Ron Hextall, Martin Brodeur, Patrick Roy, Guy Hebert, John Vanbiesbrouck, Felix Potvin, Mike Richter. Helmets with a cage: Chris Osgood (red), Dominik Hasek (blue) |
| NHL 26-27 | None yet. Who would be next: [the plan](GOALIE-MASKS-PLAN.md#who) |

Left out, as no good photo from the season was found: Bob Mason (86-87) and Jeff Hackett (95-96; the sharp cards are from a year later).

Where a goalie had two in one season:

| | Chosen | The other |
|---|---|---|
| Ron Hextall, 86-87 | The white and orange mask of the 1987 stickers | A black helmet with a cage, for a part of the season |
| Patrick Roy, 86-87 | The red mask with the club's crest, on most of the 1987 stickers | A plain white one |
| Patrick Roy, 95-96 | The avalanche, which he won the Stanley Cup in. From stickers of a year later, where it is the same as on a small picture of 1996 | A plain white one after the trade |
| Jim Carey, 95-96 | The skull with bricks, on the cards of 1995 | An eagle, on the cards of 1996 |

## Related

| | |
|---|---|
| [GOALIE-MASKS-PLAN.md](GOALIE-MASKS-PLAN.md) | Why it was done this way, what was measured, who would be next |
| [PACKS.md](PACKS.md), [HD.md](HD.md) | `masks/` in a roster pack, and how the browser gets it |
| [GET-MORE.md](GET-MORE.md), [MAKE-A-SEASON.md](MAKE-A-SEASON.md) | Faces, logos and colors, and a whole season from nothing |
| [PACK-MAKER-PLAN.md](PACK-MAKER-PLAN.md) | The web page where masks are made without commands |
