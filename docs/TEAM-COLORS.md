# Team colors by season

What the NHL clubs wore at home and on the road from 1979-80 to 1993-94, for packs of old seasons
([SEASON-PACKS-PLAN.md](SEASON-PACKS-PLAN.md)). The colors are in [tools/season-kits.json](../tools/season-kits.json). Nothing in the game
reads them yet. How to get the colors of another team or season: [GET-MORE.md](GET-MORE.md#team-colors).

In all these seasons a team wore its **light** uniform at home and its **dark** one on the road.

## Clubs with colors of their own

The others wore what the game has for 1994-95, or nearly so: Buffalo, Chicago, Edmonton, the Islanders and the Rangers in all these seasons, the new
clubs from 1991 on, and the clubs below after the seasons given.

| Club | Seasons | Home | Road | Pants |
|---|---|---|---|---|
| Atlanta, Calgary | 1979-80 to 1993-94 | White, red and yellow | Red, white and yellow, straight stripes | Red |
| Boston | 1983-84 to 1987-88 | White, gold and black | Black, **gold socks** | Black |
| Colorado Rockies | 1979-80 to 1981-82 | White, red and gold | Blue, red and gold | Blue |
| Detroit | 1979-80 to 1993-94 | White, **red arms** | Red, white band | Red |
| Hartford | 1979-80 to 1991-92 | White, green and navy | Green, white and navy | Green |
| Los Angeles | 1979-80 | **Gold**, one purple band | Purple, one gold band | Purple |
| | 1980-81 to 1987-88 | **Gold**, purple shoulders and arms | Purple, gold shoulders and arms | Purple |
| Minnesota | 1979-80 to 1980-81 | White, green shoulders | Green, white shoulders, gold | Green |
| | 1981-82 to 1987-88 | White, green, gold and black | The same | Green |
| | 1988-89 to 1990-91 | The same | Green, gold and black | Black |
| | 1991-92 to 1992-93 | As Dallas later | As Dallas later | Black |
| Montreal | 1979-80 to 1993-94 | White, red shoulders | Red, blue band on the chest | Blue |
| New Jersey | 1982-83 to 1991-92 | White, red and green | Red, green shoulders | **Green** |
| Philadelphia | 1979-80 to 1981-82 | White, orange shoulders and arms | Orange, white lower arms | Black |
| Pittsburgh | 1979-80 | White and two blues | Navy, light blue and white | Navy |
| | 1980-81 to 1982-83 | White, **gold arms** | Black, **gold arms** | Black |
| | 1983-84 | **Gold**, black arms | The same | Black |
| | 1984-85 to 1991-92 | White, **gold arms** | The same | Black |
| Quebec | 1979-80 to 1993-94 | White, blue hem | Blue, white hem | Blue |
| St. Louis | 1979-80 to 1983-84 | White, lighter blue, gold | Lighter blue, gold shoulders | Blue |
| | 1984-85 to 1993-94 | White, gold and blue | Blue, gold and white, straight stripes | Blue |
| Toronto | 1979-80 to 1991-92 | White, blue shoulders | Blue, white shoulders | Blue |
| Vancouver | 1979-80 to 1984-85 | **Yellow**, the large V | Black, the large V | Black |
| | 1985-86 to 1988-89 | **Yellow**, red and black | Black, red and yellow | Black |
| Washington | 1979-80 to 1993-94 | White, red shoulders | Red, white shoulders | Navy |
| Winnipeg | 1979-80 to 1989-90 | White, navy shoulders, red | Navy, white shoulders, red | Navy |

## How sure it is

| | |
|---|---|
| Jerseys: colors, and when they changed | Sure, but for the clubs below. From the drawings and years of [SportsLogos.net](https://www.sportslogos.net), and the clubs' pages on Wikipedia |
| Helmets, pants and socks of 1986-87 | Sure. Seen in pictures at [nhluniforms.com](https://nhluniforms.com), for the season pack of that year |
| Those of the same kit in other years | Taken from 1986-87. A helmet may have changed earlier or later than the jersey |
| Those of the other kits | Minnesota's pants: sure. The rest follow a rule: a light helmet and light socks with the light jersey, dark ones with the dark. **To be checked**: Colorado, Los Angeles 1979-80, Philadelphia, Pittsburgh 1979-80 and 1983-84, St. Louis, Vancouver to 1984-85 |
| No drawing found | Washington before 1987, Detroit before 1986, Montreal 1977-84, Boston before 1981, Buffalo 1977-83, Chicago before 1996. Wikipedia tells of no large change for them |

Small things that are left out:

- Pittsburgh changed from blue to black and gold in the middle of 1979-80. The table has the blue.
- Philadelphia wore long black pants in 1981-82 and 1982-83, and Hartford long green ones in 1982-83.
- The Rangers' road jersey said NEW YORK until 1986-87. The game writes RANGERS.
- Throwback jerseys of 1991-92.
- What the game's stripe patterns can't draw: Vancouver's V, Quebec's lilies, Washington's stars, a third stripe.

The shades are those of the game's own kits of 1994-95 (`view/hd/styles.gd`), so that the same cloth looks the same in every season.
The drawings and photos were only looked at. None of them is in this repository.

## The file

`clubs` has a list of kits for each club, by its code in `styles.gd`. `from` and `to` are the first years of the first and the last season: 1986
is 1986-87. A kit is either a whole one, in the form of `kits` in a pack ([PACKS.md](PACKS.md#files)), or `same_as` with the code of a kit
in `styles.gd`. Every club has one kit for each season it played. The whole kits
of 1986-87 come from the season pack of that year.
