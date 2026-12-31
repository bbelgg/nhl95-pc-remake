# Faces, logos and team colors

The game works without any of this. It has the 1994-95 teams, logos and colors from your own game files. Here is how to
add the rest, with prompts to paste into an AI assistant.

| | Comes by itself | You can add |
|---|---|---|
| Logos | The teams of 1994-95 | A picture for each other team |
| Team colors | The teams of 1994-95 | Home and road colors for each other team in a [pack](PACKS.md) |
| Faces | None: everyone has the same drawn face | A photo for each skater, on a Mac only |

**Which assistant.** It must be able to search the web. One that also works with files on your computer, such as Claude Code or
Codex, can save the pictures in the right place itself. A chat gives you links, and you save the files.

**Rights.** Logos and photos belong to clubs, leagues and photographers. The prompts prefer free pictures, but most are not
free. Keep them on your own computer: `private/` is not part of this repository. Do not put them in a public copy of
the game. The prompts ask for real files only, because an AI that draws a logo or a face gets it wrong.

**Check the answers.** Assistants mix up seasons, namesakes and jerseys. Open every picture once.

## Faces

You need a Mac with Apple's command line tools (`xcode-select --install`): the tool that finds the face uses macOS. Goalies keep their masks, so ask for skaters only.

1. Get the names exactly as the game has them:

   ```bash
   tools/faces.sh names > tmp/names.txt
   ```

2. Pick the players you want, 10 to 20 at a time, and paste this:

   ```text
   Find one real photo of the face of each hockey player listed below, for a private hobby project.

   The season is: 1994-95
   The players, spelled as I need them back:
   - FIRST LAST (TEAM)
   - FIRST LAST (TEAM)

   What a suitable photo is:
   - The right man. Check the team and the years, as players share names.
   - From about that season, five years either way at most.
   - From the front: both eyes and both ears about equally visible. Not from the side, not looking down.
   - No helmet, visor, cage, cap or sunglasses. The forehead and hairline show. The mouth is closed or nearly.
   - Even light, no hard shadow across the face.
   - The eyes are at least 60 pixels apart. The head alone may be a crop of a larger photo.
   - Best sources: the team's or league's portrait photos, then hockey cards with a portrait, then interviews.
     Prefer a freely licensed one, such as on Wikimedia Commons, when it is as good.
   Never generate, redraw, retouch or enlarge a face with AI. If there is no suitable photo, say so and leave him out.

   If you can save files here: save them as photos/first-last.png (convert other formats to PNG). Otherwise give me a direct link
   to each picture and the file name to use.

   Then give me two things:
   1. A table: player, page where the photo is, its year, its license or owner, anything you are unsure of.
   2. A text file named faces.txt with one line for each photo and nothing else:
      First Last|first-last.png|#3a2414|short|none
      The third part is the color of his hair in daylight, as he had it that season.
      The fourth is his hair below a helmet: short, neck or long.
      The fifth is his beard: none, stubble, moustache, goatee or full. A shadow is not a beard.
   ```

3. Look through the pictures. Then make the faces, here from the folder `photos`:

   ```bash
   tools/faces.sh all photos faces.txt
   ```

   It tells whom it left out and why: no face found, turned too far, too small, or a name that is in no roster. One man
   at a time: `tools/faces.sh add "First Last" photo.png`. Away again: `tools/faces.sh remove "First Last"`.

The game started from the project shows them at once. A built app or browser version needs a new HD pack
(`tools/web/pack-hd.py`) and a new build.

## Logos

Files go to `private/logos/`, or to `logos/` in the team's [pack](PACKS.md). A name is the pack's tag, a dash and the team's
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

If you can save files here: save them in private/logos/. Open each one and check that it is a picture, not a web page, and that its
background is transparent. Otherwise give me direct links and the file names.

Then give me a table: team, file name, page it came from, the years the logo was used, its size, anything you are unsure of.
```

A team without a file has no logo, which is better than a wrong one.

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

The answer goes under `kits` in the pack's `pack.json`, with a new `version`. If a color is not six hex digits, or a jersey does not
have eight, the game leaves the whole pack out and says which kit it was in its log.

These are the colors of the HD graphics. The classic graphics have their own in `homepals.bin` and `awaypals.bin`, and
there is no tool in this repository that makes those from the same list yet ([SEASON-PACKS-PLAN.md](SEASON-PACKS-PLAN.md#colours-and-logos)).
