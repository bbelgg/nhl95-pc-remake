# What making season packs has taught (from 2027-01-01)

Notes from NHL 86-87 and NHL 95-96, written down while they are made. The tools and the prompts in [GET-MORE.md](GET-MORE.md) are changed to match.
How a season pack is made is in [SEASON-PACKS-PLAN.md](SEASON-PACKS-PLAN.md).

## Where pictures of players come from

A script asks a site's `robots.txt` first. A site that shows a bot check or refuses AI tools is left alone, also when a browser would get in.

| Source | A script may | What it has |
|---|---|---|
| Wikimedia Commons, found through Wikidata | Yes, slowly: it answered 429 after three pictures at one every two seconds | Free licenses. A picture of 180 of the 400 men looked for, most of them taken after their careers |
| nhlhockeystickers.com | Yes: nothing in its rules or terms against it on 2027-01-01, a picture a second | A shop with 36,000 stickers. Its site map has the name and the picture of each. Panini 1987 has a portrait of 300 of our 439 men of 1986-87, 500 x 620 pixels, straight ahead, without a helmet, in the club's colors |
| collectibles.com | Yes, a page every four seconds | Cards by player, large scans. Two men in five of 1986-87 have a page |
| puckjunk.com | Yes | Reviews of team sets with some cards as pictures. Chicago 1986-87: eight portraits, 252 pixels wide |
| imageevent.com | Yes, a request every two seconds | One picture of a whole set, so a face or two in each |
| tcdb.com, laststicker.com | No: bot check | Every card and sticker, so a person can look there and save pictures by hand |
| hockeydb.com | No: AI tools are refused | Photos by team and season |

## Faces

- A portrait of 252 x 468 pixels, with the head about 80 pixels wide, is enough for a good face and a fair goal card.
- Wikidata finds a man by name, occupation and birth year. The birth year tells namesakes apart. Names need their accents there
  (Mats Näslund) and their usual form (Ray Bourque).
- A pack can have two men of one name. The tool then wants the team: `Greg Adams (NJ)`.
- **Sticker albums are the best source from 1987 on.** The Panini albums have nearly every regular player as a portrait. Look there first and only then at cards.
  The photos are a season older than the album: the one of 1987-88, which the shop calls 1987, shows the men of 1986-87.
- **Names are spelled in many ways**: Ray and Raymond Bourque, Ziggy and Zigmund Palffy, Ozolinsh and Ozolnish. The tool matches these itself and says so. It only asks
  about the less sure ones, as John Garrett is not John Barrett. `names.json` in the photo folder holds the answers.
- **Cards are the best source for older seasons.** A man's page on collectibles.com (`/register/first-last`, open to scripts, no ban in its terms
  on 2027-01-01) lists his cards by year, many as scans of 800 x 1090 pixels. The card tells the year, the team and the name, so
  it is easy to see that it is the right man. Of the 439 men of 1986-87, 194 have such a page.
- One request every four seconds there. At a faster pace it gave errors.
- Of a man's cards, take the one where the face is largest, looks straight ahead and is nearest to the season. macOS can measure this.
  Leave out drawings, cards with several men, scans on their side, and modern cards of old players.
- A photo with a helmet is good enough for the game, as he wears one there. Nothing is seen of his hair then: look at another card for its color.

- **A small or side-on photo is still worth having.** As a face on the ice it is only blocks, but on the goal card it is easy to know the man (tried with Rick
  Middleton, 15 pixels between the eyes, and Dale Hawerchuk, turned 31 degrees). The tool now does this by itself.

- **From about 1994 on nearly every photo is from a game.** In 1995-96, 466 of 546 men have a face or photo, but only about three in five of the new ones
  are good enough for the ice. In 1986-87 it was 378 of 441 men, and nine in ten of those.
- The measurement takes the largest face that looks ahead, which is not always the best one: for Paul Kariya it chose a green hologram, for Dale Hawerchuk
  a blue one, and for Kelly Chase a child in a cap. For the stars and your own team, look at every photo of each man. What you choose
  yourself (`picked` in `note`) stays when the tool chooses again.
- Faces made for 1994-95 also suit the season after it (`--general`). Most of the stars came that way.

- **Today's players** (NHL 26-27): stickers and cards show the whole man in a game, so a face is about 55 pixels wide and under a helmet and visor. Wikimedia Commons has
  a photo of 547 of the 703 skaters, with faces twice as large. So there the order is turned around: Commons first, then stickers, then cards for the rest.
  The newest sticker still tells who has a beard this season.
- Ask Commons for the addresses of 50 pictures in one question of its API. One question for each picture was answered with 429 and a wait of ten minutes after 30.
- The largest face on a game photo can be a spectator's ("Mattias Ekholm"), and the photos in a man's own category on Commons can show a teammate or the man he plays against
  ("Andreas Englund" was number 41 of Seattle). Compare the number on the helmet. `refuse` takes the next photo.
- Look at the finished pictures too, not only at the sheets of photos: in two of 581 the face was made of a man behind him. The tool now takes the same face in both steps.
- Wikidata has many men under a spelling with accents: Jiří Kulich, Juuso Välimäki. Its search finds them, and the tool now asks it: 143 of 151 men who were unknown before.
- The pictures themselves come slowly from Wikimedia: about 100 at first, then a wait of ten minutes, in the end after every few. So the tool gets the best players' first, and the rest
  can come in a later version of the pack. There is no faster source that allows it: NHL.com has the best portraits and does not.
- Look at the stars by hand. A large free photo of a man who looks a little aside is better on the goal card than a printed sticker from the front (`pick`).
- A small sticker must not stop the search for a larger photo: a face counts as settled from 90 pixels on.

### Photos of the wrong man

Four of the first 70 photos were of somebody else. `tools/face-photos.py` now finds these by itself, but look at the sheets all the same:

- A namesake in another sport: the pages of Tom McCarthy and John Anderson hold baseball cards. The page says which sport it is about. Some hockey players
  also played baseball (Clark Gillies), so a card from such a page counts when a hockey club or position is printed on it.
- A picture that the site has with the wrong man: "Curt Fraser" was a sticker of Denis Savard and "Al Secord" one of Greg Johnston. The Mac reads the name on
  each card. `name?` on a sheet means that it could not be read: look at that card yourself.
  One of the first three with `name?` was the wrong man ("Hakan Loob" was Jesper Mattsson), so such a card is taken only when there is no other.
- A page's own search data does not always come in the same order, so look for the name of the sport, not for its place.

## Statistics

- `tools/season-check.py <season folder> <databank zip>` compares every skater's line with Wikipedia: the club's season page first, then the man's own page.
  1995-96: all 904 lines are the same. 1986-87: 662 of 670 are the same, seven men have no table there, and one (Jim Benning) changed clubs in the season.
  Four clubs of 1986-87 have no table of players on their page, so their men were checked on their own pages.
- The databank was right in both cases where a club's page said something else (Gary Suter, Ulf Samuelsson).

- Today's seasons: MoneyPuck's files and Wikipedia's club pages had the same games, goals and assists for 872 of 940 skaters of 2025-26. Of the 18 that differ, most
  were mistakes on two club pages. MoneyPuck's own file has no goals of five against three, so those are counted from its list of shots.
- Wikipedia's page of the whole league repeats the best players. Count club pages only, or the stars have everything twice.
- **Rate from three seasons, not one.** After one bad year the best goalie of his time was a 59. And count what the shots against him were worth, or a goalie is only as good
  as his team.
- A pack can look finished and start the wrong goalie: about half the clubs of NHL 26-27 did. `tools/roster-pack.py report` looks for that.

## Kits and logos

- **Research beats memory.** NHL 26-27 had 17 clubs with an old or wrong jersey, and nobody had noticed. Give every club two sources, and ask for each of the eight parts.
- Dark at home is not a rule everywhere: KalPa is yellow in both, and in 1992-93 Jokerit wore the same green jersey home and away.

- Look at every team, home and away, in one picture: `tools/team-colors.py picture`. It showed at once that ten teams of 1986-87 had the game's small crest and
  the Rangers a shield in place of their lettering, which nobody had seen in the matches.
- `"original": true` in `season.json` is right only when both jerseys are as in 1994-95. The logo then comes from the game itself, so no file is needed.
- A set number is not its place in the list: a season has one like 126. Two tests had counted 0, 1, 2.

- A goalie's or skater's card from the season itself is the best proof of a jersey: the collected photos show most teams, home and away.

- Each season has a page of its own on nhluniforms.com (`/1986-87/1986-87.html`) with a drawing of every club's home and away set, helmet and pants. Put them beside
  the picture of `tools/team-colors.py picture`. The gloves are not drawn there, so look for those on cards: the Devils had red and Quebec blue ones.
- The lettering of a jersey can only be one that the original game has. The Rangers' road jersey said NEW YORK in 1986-87, and the pack shows RANGERS.
- SportsLogos.net dates every jersey and jersey logo by season, and nhluniforms.com draws each club's set of a season. Use both.
- The stripe `SKATE` is the only one that fills the hem to the bottom, in the color of the pants. It suits a club whose hem is as dark as its pants
  (Philadelphia). The gloves have the color of the pants, unless the kit has `"gloves"`:
  Winnipeg had red pants and blue gloves.

## Teams, lines and ratings

- A traded man belongs to the club of his most games. `"moves"` in `season.json` puts him where players remember him: the Flyers of 1995-96 are those of
  the spring, with Dale Hawerchuk.
- Every club needs two goalies. Toronto had one in 1995-96, until Don Beaupre was moved there.
- The tool's lines are a guess from the ratings, and for the Flyers all three pairs were wrong. `"lines"` has the real ones. If nobody lists them, they can be
  worked out from the reports of the games: who scored together, and whose plus-minus rises and falls together. For real pairs that agreed
  0.66 to 0.82, for other pairs 0.27 at most.
- Goals and assists do not tell how fast a man skates or how well he defends. `"ratings"` corrects that. Good grounds for it: his rating in the original
  game, the awards of the season (Selke, Norris, Vezina) and the skills contest of the All-Star weekend. Leave a rating alone without such a ground.
- Jersey numbers: the club's season article on Wikipedia has them. One season has several men with two numbers, so look twice where two men of a club share one.

## In the builds

- A pack in `private/packs/` goes into every build. Its `logos/` and `faces/` go into the HD graphics (`tools/web/pack-hd.py`), as pictures never go into the
  game's own package.
