# Goalie masks plan (2027-01-01)

Goal: a goalie wears his own mask in the HD graphics, made from real photos of it and never invented.

Status: steps 1 to 3 are built (2027-01-01): the ten goalies of NHL 94-95, then those of NHL 86-87 and 95-96. How it works and how to make more: [GOALIE-MASKS.md](GOALIE-MASKS.md).
Open: NHL 26-27 (step 4).

## Is it worth it?

**The full plan, 40 masks correct from every side: no. A small version, the front of ten masks as a trial: yes, as a nice detail.**

How much of a mask a player sees was measured in three matches that the computer played, at 497 moments:

| | |
|---|---|
| Width of a mask in play | 22 pixels in a window of 1440 x 810, 39 at 2560 x 1440. That is 1.5 % of the picture's width |
| A goalie is in view | 60 % of the time |
| ...and mostly the front of his mask shows | 31 % of the time |
| ...and mostly the back of it | 16 % of the time. The goalie at the near net has his back to the camera |
| ...and mostly a side, or a mix | the rest |

- **The forehead and the top show most**, as the camera looks down and a goalie in play bows his head. The chin is hardly seen.
- **The cage is in front of the face** and covers the middle of the front in any case. The game draws its bars.
- **Nothing shows a mask large.** The goal camera comes nearly twice as close, but goes to the scorer, so a goalie is seldom in it. The card after a goal has the scorer's photo, and no goalie sits on the bench.

Martin Brodeur's real mask was tried in a match, from one hockey card. At 2560 x 1440 his mask is easy to tell from the plain one, and the red devil on the
forehead can be made out. In the small window only red, black and white remain. Two or three plain patches in the right colors looked no better than today's mask.

So these are not worth making: fine detail, the back plate's picture, small lettering, and separate photos of both sides. What is worth making is the
large shapes and the colors of the forehead, the top and the sides.

## How a mask is drawn now

Every goalie has the same one: two round shapes on the head of the goalie's model (`armour()` in `tools/live/model.py`), painted by a formula in
`view/hd/live.gdshader` (`MASK`). The shell has the color of the team's helmets, the sides the second color, the chin the color of the stripes. So it changes
with the jersey. There is no picture, and nothing goes by the goalie's name.

`view/hd/faces.gd` already gives a man his face by name, team and pack. Masks can follow the same way.

## The small version

### Files

A folder `masks/` in the roster pack, beside `logos/` and `faces/`:

| File | |
|---|---|
| `masks/masks.json` | A row for each goalie, by his name in small letters, as in `faces.json`; `name (team)` where two men share a name |
| `masks/martin-brodeur.png` | The front of his mask as if it were flattened: 256 x 256 pixels, a few flat colors, clear where no photo shows it |

| In a row | |
|---|---|
| `file` | The picture. Left out for a plain mask or a helmet |
| `shape` | `mask`, or `helmet` for a player's helmet with a cage |
| `shell`, `cage` | Two colors: what no photo shows, and the bars. Without `shell` it goes with the jersey, as a helmet did |
| `season`, `from`, `license` | When he wore it, where the photo is from and under what terms |

NHL 1994-95 has its masks in `private/masks/`, like its faces.

### What he wears

1. The mask in his pack, for his name and team.
2. Otherwise today's plain mask in team colors. So nobody is without one, and nothing looks broken.

- **A mask never comes from another set**, unlike a face: a mask belongs to a club and a season. Patrick Roy of Colorado must not get his Montreal mask.
- **Both jerseys**: a real mask is the same at home and away. A helmet follows the jersey, unless a photo shows that it did not, as with Dominik Hasek's blue one.
- **In a league** a traded goalie keeps his mask.
- **Classic graphics**: nothing changes. Online both players see their own, as with faces, and the match is the same.

### Shapes

| Shape | |
|---|---|
| Mask with a cage | The model as it is |
| Helmet and cage | The same model, bent and painted in the shader: the shell ends at the brow, below it a larger cage, the face and the neck. Hasek is the best known |
| Full fiberglass mask with eye holes | Not made. It was nearly gone by 1986-87. To be added if one of the ten wore it |

The model file does not change, so the HD graphics need no new version.

### Size

The ten masks are 43 KB together, beside some 3 MB of faces. They travel with the faces of the same set, so the download gets no new step.
What leaves out faces (`NHL95_HD_FACES=0`, a zip without `--faces`) leaves out masks too, as both are made from other people's photos.

## From a photo to the file

`tools/masks.sh`, for one to three photos a mask:

1. **Place it.** Six to eight points are marked on the photo: top, chin, both edges and two corners of the cage. An AI assistant can do it and a person checks. The tool works out how
   the head is turned.
2. **Flatten it.** Each place of the mask takes its color from the photo that sees it best. The cage and the face behind it are left out.
3. **Clean it.** The colors are reduced to the 3 to 8 that the mask has, which removes shine, shadow and the dots of print. They are picked from the photo by hand.
4. **Leave gaps empty.** What no photo shows gets the color of the shell. It is not mirrored from the other side, painted in or made by AI.
5. **Look at it**: a sheet with the photo, the flat picture and the goalie in game size from four sides.

## Where photos come from

| Source | Tried on 2027-01-01 | |
|---|---|---|
| nhlhockeystickers.com | Open to scripts | Nearly all of the goalies of the older sets that were looked up; not Glenn Resch. Igor Shesterkin, Andrei Vasilevskiy, Ilya Sorokin and Connor Hellebuyck up to 2025. None of Jesper Wallstedt |
| collectibles.com | Open to scripts, a page every four seconds | Large scans, 800 x 1100 pixels: the best for 1994-96, often from the front |
| Wikimedia Commons | Slow: it refuses requests that come too fast | Free licenses. Two photos in Shesterkin's own category |
| Clubs' and news sites' mask pages for 2026-27 | Found by a search, not opened | Close pictures. Their terms have to be read first |

- **The season counts.** Goalies change masks nearly every year. A photo from another season is used only if a second source says that it is the same mask.
- Portraits in sticker albums are often without a mask, so game cards are better here, the other way round from faces.
- Cards and stickers are other people's pictures. They stay in `private/photos/<id>/masks/`. Where each is from is in `recipe.json` beside the finished masks, which stay in `private/` too.

## Who

**The best by the game's own overall rating, one for each club**, as the second goalie hardly plays. From the packs as they were on 2027-01-01:

| NHL 94-95 | NHL 86-87 | NHL 95-96 | NHL 26-27 |
|---|---|---|---|
| Ed Belfour | Ron Hextall | Daren Puppa | Andrei Vasilevskiy |
| Patrick Roy | Mike Liut | Jim Carey | Logan Thompson |
| Dominik Hasek | Patrick Roy | Ron Hextall | Jake Oettinger |
| Felix Potvin | Bill Ranford | Martin Brodeur | Mackenzie Blackwood |
| Martin Brodeur | Bob Sauve | Chris Osgood | Linus Ullmark |
| Mike Richter | Mike Vernon | Dominik Hasek | Ilya Sorokin |
| Curtis Joseph | Clint Malarchuk | Patrick Roy | Connor Hellebuyck |
| John Vanbiesbrouck | Glen Hanlon | Guy Hebert | Pyotr Kochetkov |
| Bill Ranford | Bob Mason | Jeff Hackett | Joel Hofer |
| Tom Barrasso | Andy Moog | John Vanbiesbrouck | Igor Shesterkin |

- In 1986-87 Grant Fuhr comes second to Moog in Edmonton. Both have theirs. Bob Mason was left out: no photo.
- In 1995-96 Vanbiesbrouck, Felix Potvin and Mike Richter are level for the last place. All three have theirs. Jeff Hackett was left out: no photo from that season.
- Glen Hanlon and Grant Fuhr (86-87) and Mike Richter (95-96) are their club's second goalie in the pack, so their masks show when somebody picks them.
- NHL 26-27 is being worked on, so its list is made again when that pack is finished.

A goalie without a good photo is left out and named, not replaced by a guess.

## Order

| | Step | Size |
|---|---|---|
| 1 | **Trial**: the mechanism, the helmet shape, tests with an invented mask, and the ten of NHL 94-95. Before and after in real matches | Medium |
| 2 | **Look at it and decide.** If the gain is too small, stop here. Nothing else depends on it | Small |
| 3 | NHL 86-87 and 95-96. Goalies with the same mask in two sets need it made once | Medium, mostly looking for photos |
| 4 | NHL 26-27: the most detailed masks, so the most work and the least seen | Medium |
| 5 | The guide for players: how to find photos and a prompt in GET-MORE.md; PACKS.md, HD.md, MAKE-A-SEASON.md; the changelog | Small |

Before step 1 the other work in this folder is committed, as it changes some of the same files.

## In the league maker

On the page **Faces** of [PACK-MAKER-PLAN.md](PACK-MAKER-PLAN.md), a goalie has *Mask* beside his face: drop a photo in, drag the six points onto it, pick the colors, see
him in game size. Or choose only a shape and two colors, without a photo. It uses the same steps as the tool, so it comes with that page's step 4.

## Changes in the code

| | |
|---|---|
| `view/hd/masks.gd` | New: reads `masks.json`, finds a goalie's row, gives it to the shader |
| `view/hd/live.gd`, `live.gdshader` | `meet()` calls it; the paint of `MASK` takes the picture, the helmet shape |
| `rosters/PackInstall.gd`, `tools/roster-pack.py` | Accept and pack `masks/`, with the limits that faces have |
| `tools/web/pack-hd.py` | The masks of a set go with its faces |
| `tools/masks.sh`, `tools/masks.gd` | New: from photo to file. In Godot, so that it runs wherever the game does |
| Tests | His mask, none from another set, the plain one without a file, a broken file, both jerseys, a zip with masks |
