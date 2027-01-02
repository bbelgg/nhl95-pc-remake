# Faces, logos and team colors

The game works without any of this. It has the 1994-95 teams, logos and colors from your own game files. Here is how to
add the rest, with prompts to paste into an AI assistant.

| | Comes by itself | You can add |
|---|---|---|
| Logos | The teams of 1994-95 | A picture for each other team |
| Team colors | The teams of 1994-95 | Home and road colors for each other team in a [pack](PACKS.md) |
| Faces | None: everyone has the same drawn face | A photo for each skater, for everyone of that name or for the teams of one pack. In the [league maker](PACK-MAKER-PLAN.md) on any computer, or by command on a Mac |
| Goalies' masks | None: a plain one in the team's colors | One from photos for each goalie ([guide and prompt](GOALIE-MASKS.md)) |

**Which assistant.** It must be able to search the web. One that also works with files on your computer, such as Claude Code or
Codex, can save the pictures in the right place itself. A chat gives you links, and you save the files.

**Rights.** Logos and photos belong to clubs, leagues and photographers. The prompts prefer free pictures, but most are not
free. Keep them on your own computer: `private/` is not part of this repository. Do not put them in a public copy of
the game. The prompts ask for real files only, because an AI that draws a logo or a face gets it wrong.

**Check the answers.** Assistants mix up seasons, namesakes and jerseys. Open every picture once.

## Faces

**In the league maker, on any computer:** *Faces and masks*. Drop photos there that are named after their players, such as `First Last.jpg`; the faces are found and painted, and points can be dragged where one is wrong.
*Find photos with AI* and *Hair and beard with AI* have the two questions of this page, filled in with the players of the pack. No photo leaves the computer.

**By command** you need a Mac with Apple's command line tools (`xcode-select --install`): the tool that finds the face uses macOS. Goalies have a mask instead ([how](GOALIE-MASKS.md)), so ask for skaters only.

A man looks different in another season. So the faces for a [roster pack](PACKS.md) go into that pack and are for its teams only. For a
pack, add `--pack` and its ID to each command below, such as `--pack nhl8687`. Without it a face is for every man of that name,
except where his pack has one of its own.

**For a whole season pack** a tool does most of it, from old stickers and hockey cards of the years around the season. Sticker albums have a
portrait of nearly every regular player from about 1987 to 1994:

```bash
tools/face-photos.py find nhl8687
```

```bash
tools/face-photos.py choose nhl8687
```

The first takes about two hours for 400 men, as it does not hurry the sites, and goes on where it was stopped. It gets the best sticker of everyone first, and you can
choose while it is still at work. Names with another spelling it matches itself, and it asks about those it is not sure of: if `peter-anderson` really is your man, write
his name there into `names.json` beside the photos, such as `{"Perry Anderson": "Peter Anderson"}`. `find nhl8687 --commons` then looks for the rest on
Wikimedia Commons. The second picks each man's best photo and makes sheets to look at in `private/photos/nhl8687/`, with
`choice.csv` beside them. When more photos have come, `choose nhl8687 --new --better` gives a man a clearly better one and shows only the new heads. With `--general` a man who already has a face for everybody keeps it. It leaves out cards of another sport and cards with another player's name on them.
Look at every face all the same: is it the right man? If not, `tools/face-photos.py refuse nhl8687 "First Last"` and `choose` again takes the next best photo of him; or put one of your own in `own/first-last.jpg`. `tools/face-photos.py pick nhl8687 "First Last" commons/first-last_1987_0.jpg` takes the photo you name. Refuse
a face behind a cage and one in colored light too. `none` in place of the file means that he gets no photo at all. To take another of his photos, write its file name there and `picked` in `note`. `name?`
on a sheet means that no name could be read on the card. `card` in the column `good` means a small photo, or one from the side: it is shown when he
scores, and on the ice he keeps the drawn face in his own colors. A helmet or a cap in the photo is taken off his forehead. If some of it is left, or his own hair is gone, write `yes` or `no`
in the column `helmet`. Then fill in his hair and beard. An AI assistant that sees pictures can do that:

```text
These sheets show heads of hockey players with their names. Describe the hair and beard of each of them.
hair: black, dark, brown, light, blond, red or gray. The color in daylight. Under a helmet look at his eyebrows, sideburns and neck.
length: his hair below a helmet: short, neck or long.
beard: none, stubble, moustache, goatee or full. A shadow is not a beard.
Then list, apart from that, whose face is behind a cage, blurred, in colored light or a drawing, and who cannot be the man of that name in that season.
Do not guess: leave a man out if you cannot see it. Answer as lines of: player,hair,length,beard
```

Save the answer as a file, and `tools/face-photos.py fill nhl8687 answers.csv` puts it into `choice.csv` and says what it did not understand.

Last, the faces, into the pack:

```bash
tools/face-photos.py make nhl8687
```

You can run it as often as you like: it makes only the faces that are new or changed, and takes away the one of a photo you refused. With `--all` it makes every face again, such as after a newer version of the tool.

**For single players**, or for a pack that is of no season:

1. Get the names exactly as the game has them:

   ```bash
   tools/faces.sh names --pack nhl8687 > tmp/names.txt
   ```

   For a pack each name has its team. Where two teams have the same name, the line says so. If they are two men, keep the
   team in the name everywhere: `Greg Adams (NJ)`.

2. Pick the players you want, 10 to 20 at a time, and paste this:

   ```text
   Find one real photo of the face of each hockey player listed below, for a private hobby project.

   The season is: 1986-87
   The players, spelled as I need them back:
   - FIRST LAST (TEAM)
   - FIRST LAST (TEAM)

   Any real photo of his face is better than none. Look for one from that very season first. If there is none, take the
   one closest to it in age, from any year, also from after his career. Say in the table which year it is from.

   This must always be true:
   - It is the right man. Check the team and the years, as players share names. If you are not sure, leave him out.
   - It is a real photo, and both his eyes show.

   Between photos of about the same age, choose by this:
   - From the front: both eyes and both ears about equally visible. Not from the side, not looking down.
   - No helmet, visor, cage, cap or sunglasses. The forehead and hairline show. The mouth is closed or nearly.
   - Even light, no hard shadow across the face.
   - The larger one: best when the eyes are 60 pixels apart or more. The head alone may be a crop of a larger photo.
   - Best sources: the team's or league's portrait photos, then hockey cards with a portrait, then interviews.
     Prefer a freely licensed one, such as on Wikimedia Commons, when it is as good.
   Never generate, redraw, retouch or enlarge a face with AI. If there is no photo of him at all, say so and leave him out.

   If you can save files here: save them as photos/first-last.png (convert other formats to PNG). Otherwise give me a direct link
   to each picture and the file name to use.

   Then give me two things:
   1. A table: player, page where the photo is, its year, its license or owner, anything you are unsure of.
   2. A text file named faces.txt with one line for each photo and nothing else:
      First Last|first-last.png|#3a2414|short|none
      The third part is the color of his hair in daylight, as he had it that season,
      not gray from a later photo.
      The fourth is his hair below a helmet: short, neck or long.
      The fifth is his beard: none, stubble, moustache, goatee or full. A shadow is not a beard.
   ```

3. Look through the pictures. Then make the faces, here from the folder `photos`:

   ```bash
   tools/faces.sh all photos faces.txt --pack nhl8687
   ```

   It tells whom it left out and why: no face found, too small, or a name that is in no roster. From a small photo or one from the side he has only the goal card and his colors. One man
   at a time: `tools/faces.sh add "First Last" photo.png`. Away again: `tools/faces.sh remove "First Last"`.

The faces of a pack show the next time the game starts, with the HD graphics on. To have them on another computer or in the browser, make a zip and install it
under Extras > Roster packs:

```bash
tools/roster-pack.py sum <folder of the pack>
tools/roster-pack.py zip <folder of the pack> nhl8687.zip --faces
```

Without `--faces` the zip has none, as the photos are not yours to give away. A newer version of a pack without faces keeps those that
you have made; removing the pack removes them too, so keep the photos and `faces.txt`.

Faces made without `--pack` show at once in the game started from the project. A built app or browser version needs a new build.

## Logos

Files go to `logos/` in the team's [pack](PACKS.md). A name is the pack's tag, a dash and the team's
code, both from its `pack.json`: `NHL27-SEA.svg`.

| Ending | Used |
|---|---|
| none | Everywhere, if there is no other |
| `-dark`, as in `NHL27-SEA-dark.svg` | On dark jerseys and on the scoreboard |
| `-light` | On light jerseys and on the ice |

```text
Find the official logo file of each hockey team listed below, for a private hobby project.

The season is: 2026-27
The teams, with the file name I need:
- Seattle Kraken: NHL27-SEA
- TEAM: TAG-CODE

What I need for each:
- The logo on the front of the jersey in that season. Not an anniversary logo, a wordmark or a later or earlier version.
- The original artwork: SVG if there is one, else PNG with at least 512 pixels on the longer side. No JPG.
- A transparent background, not a white box and not a drawn checkerboard. Cropped close to the logo.
- If the team has an official version for dark backgrounds, that too, with -dark at the end of the name.
Never draw, trace, generate or recolor a logo. If you find no real file, say so and leave the team out.
Best sources: the team's or league's own site and media pages, then Wikipedia and Wikimedia Commons.

If you can save files here: save them in the folder logos/ of the team's pack. Open each one and check that it is a picture, not a web page, and that its
background is transparent. Otherwise give me direct links and the file names.

Then give me a table: team, file name, page it came from, the years the logo was used, its size, anything you are unsure of.
```

A team without a file has no logo, which is better than a wrong one.

**A real logo on a plain background**, such as a white box, needs no photo editor:

```bash
tools/cut-logo.sh ~/Downloads/kraken.png private/packs/nhl2627 SEA-dark
```

It takes the background off, crops the picture and saves it under the right name. The logo itself is not touched. `--holes` also clears the background inside the
logo, as in an O; `--round` is for a round logo that touches the edges; `--chest` makes what a team wears on its chest in place of its logo, such as its name. Look at the
result: when the logo has the color of its background in it, such as white on white, leave `--holes` out or find a file with another background.

The game makes the small logos of the classic graphics from these files by itself. To see and retouch them: [PACKS.md](PACKS.md#logos-in-the-classic-graphics).

## Team colors

A logo tells the club's colors but not which part of which jersey has them. So the colors come from the **home and the
road uniform** of the season. For NHL seasons from 1979-80 to 1993-94 they are collected already: [TEAM-COLORS.md](TEAM-COLORS.md).

For any other team or season:

```text
Find out what the home and the road uniform of each hockey team below looked like, and describe them for a game.

League and season: LEAGUE, SEASON
Teams, with the code I use:
- TEAM: CODE

Work from the uniforms, not from the logo. For each team find a picture of the whole home uniform and of the whole road uniform of
that very season, from at least two sources: a uniform database or drawing, and photos from games. Watch for these mistakes:
- Which jersey was worn at home changes. The NHL wore white or a light color at home from 1970-71 to 2002-03, and dark since.
- Jerseys, pants and helmets change in different years. Alternate, anniversary and throwback jerseys do not count.
- Photos shift colors. Take the shade from an official color code or a clean drawing, and use photos for what is where.

For both uniforms give the color of these eight parts, in this order, as six hex digits without #:
1. body: the main color of the jersey
2. shoulders: the yoke; the same as the body if there is none
3. sleeves: the main color of the arms between shoulder and stripes; often the same as the body
4. stripe: the widest stripe at the waist and on the sleeves
5. second stripe: the next one, or its edges
6. helmet
7. pants
8. socks: their main color, not the stripes
Use the same hex value for the same cloth everywhere. White is f8fafc and black is 23252c.

Also choose for each team:
- stripe, the pattern at the waist: BAND (one wide band), SPLIT (two bands apart), EDGED (a wide band with thin edges),
  DOUBLE (two thin lines), CUFF (at the very end of the sleeves and the bottom), ANGLED (slanting)
- pads, for the goalie: RAILS, BARS, SLASH, CHEVRON, PANEL or STACK, as you like
- leather, the main color of the goalie's pads

Answer with
1. a table: team, home uniform in words, road uniform in words, sources, and how sure you are of each of the eight parts;
2. JSON in exactly this form, all teams in one object:
"CODE": {"stripe": "EDGED", "pads": "RAILS", "leather": "ece7dc",
  "home": ["body", "shoulders", "sleeves", "stripe", "second", "helmet", "pants", "socks"],
  "road": ["body", "shoulders", "sleeves", "stripe", "second", "helmet", "pants", "socks"]}
Say "not sure" where you are not, rather than guessing.
```

Save the JSON as a file, with `{` and `}` around it, and give it to the pack. This changes the HD and the classic graphics together:

```bash
tools/team-colors.py set nhl2627 colors.json
```

Only what is in the file changes, so a correction can be as short as `{"SEA": {"road": {"helmet": "white"}}}`, or a line without a file:

```bash
tools/team-colors.py set nhl2627 SEA road helmet=white socks=f8fafc
```

If something is wrong, such as a color that is not six hex digits, it lists every mistake and changes nothing. Then look at all teams in one picture, and compare it with photos:

```bash
tools/team-colors.py picture nhl2627 tmp/kits.png
```
